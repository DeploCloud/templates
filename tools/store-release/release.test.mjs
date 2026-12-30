import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { generateKeyPairSync } from "node:crypto";
import { cpSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";

import { generate, parseConfig } from "./blueprint.mjs";
import { message, plan, repository } from "./fixtures.mjs";
import { check, readRelease, sign, storeProblems } from "./release.mjs";

const IMAGE = `busybox:1@sha256:${"a".repeat(64)}`;
const COMPOSE = `services:
  web:
    image: ${IMAGE}
    volumes: [data:/data]
  db:
    image: ${IMAGE}
    volumes: ["other:/data"]
volumes:
  data: {}
  other: {}
`;
const CONFIG = `[[config.domains]]
serviceName = "web"
port = 8_080
[config.env]
KEY = "\${password:16}"
[[config.mounts]]
filePath = "fixed.conf"
content = """
listen 80
"""
[[config.mounts]]
filePath = "secret.conf"
content = """
key \${password:16}
"""
`;
const ID = "app/default";

function published(t) {
  const repo = repository(t);
  repo.template(ID, COMPOSE, CONFIG, plan());
  repo.publish();
  return repo;
}

test("build, sign, publish, then the next release", (t) => {
  const repo = repository(t);
  repo.template(ID, COMPOSE, CONFIG, plan());
  repo.write("templates/other/default/docker-compose.yml", "not even yaml: [");
  assert.equal(check(repo)[0].next, 1);
  const [directory] = repo.build();
  assert.throws(() => readRelease(directory, repo.keys), /release\.sig/);
  assert.equal(readRelease(directory, null).publishedAt, null);
  const now = new Date("2026-12-29T18:00:00.000Z");
  const release = sign(directory, repo.pem, { ...repo, now });
  assert.deepEqual(Object.keys(release), [
    ...["type", "template", "variant", "release", "version", "minDeplo", "publishedAt"],
    ...["auto", "security", "message", "steps", "files"],
  ]);
  assert.equal(release.publishedAt, "2026-12-29T18:00:00.000Z");
  assert.equal(readFileSync(join(directory, "docker-compose.yml"), "utf8"), COMPOSE);
  assert.throws(() => sign(directory, repo.pem, repo), /already signed/);

  cpSync(directory, join(repo.root, "releases", ID, "1"), { recursive: true });
  const [idle] = check(repo);
  assert.deepEqual([idle.last.release, idle.next, idle.problems], [1, null, []]);
  assert.deepEqual(repo.build(), []);

  repo.write(`templates/${ID}/docker-compose.yml`, `${COMPOSE}# new\n`);
  assert.match(check(repo)[0].problems.join(), /version 1\.0\.0 is already published/);
  repo.write(`releases/${ID}/plan.json`, plan({ version: "2.0.0", auto: false, message }));
  const [second] = repo.build();
  assert.match(second, /app\/default\/2$/);
  assert.equal(sign(second, repo.pem, repo).release, 2);
});

test("a published release cannot be touched", (t) => {
  const repo = published(t);
  const home = join(repo.root, "releases", ID);
  assert.deepEqual(check(repo)[0].problems, []);
  const spoil = (name, edit) => {
    const file = join(home, "1", name);
    const text = readFileSync(file, "utf8");
    writeFileSync(file, edit(text));
    const { problems } = check(repo)[0];
    writeFileSync(file, text);
    assert.equal(problems.length, 1, name);
    return problems[0];
  };
  assert.match(spoil("docker-compose.yml", (text) => text.replace("busybox", "evil")), /checksum/);
  assert.match(spoil("template.toml", (text) => `${text}\n`), /checksum/);
  assert.match(spoil("release.json", (text) => text.replace('"auto": true', '"auto": false')), /signature/);
  assert.match(spoil("release.json", (text) => `${text} `), /signature/);
  assert.match(spoil("release.sig", (text) => `${text[0] === "A" ? "B" : "A"}${text.slice(1)}`), /signature/);
  assert.match(spoil("release.sig", () => ""), /signature/);

  cpSync(join(home, "1"), join(home, "2"), { recursive: true });
  assert.match(check(repo)[0].problems[0], /describes another release/);
  cpSync(join(home, "1"), join(home, "3"), { recursive: true });
  rmSync(join(home, "2"), { recursive: true });
  assert.match(check(repo)[0].problems[0], /skips a number: 1, 3/);
  rmSync(join(home, "3"), { recursive: true });
  repo.write(`releases/${ID}/draft/x`, "");
  assert.match(check(repo)[0].problems[0], /unexpected draft/);
});

test("an app that left the Store keeps its releases", (t) => {
  const repo = published(t);
  rmSync(join(repo.root, "templates/app"), { recursive: true });
  assert.notDeepEqual(check(repo)[0].problems, []);
  for (const name of ["plan.json", "check.sh"]) rmSync(join(repo.root, "releases", ID, name));
  const [gone] = check(repo);
  assert.deepEqual([gone.id, gone.last.release, gone.next, gone.problems], [ID, 1, null, []]);
  assert.deepEqual(repo.build(), []);
  repo.write(`releases/${ID}/1/release.json`, "{}");
  assert.match(check(repo)[0].problems.join(), /signature is not valid/);
});

test("only the committed keys sign", (t) => {
  const repo = repository(t);
  repo.template(ID, COMPOSE, CONFIG, plan());
  const [directory] = repo.build();
  const pem = (type) => generateKeyPairSync(type, { modulusLength: 2048 }).privateKey.export({ type: "pkcs8", format: "pem" });
  assert.throws(() => sign(directory, pem("ed25519"), repo), /does not match a committed public key/);
  assert.throws(() => sign(directory, pem("rsa"), repo), /does not match a committed public key/);
  assert.throws(() => sign(directory, "nonsense", repo));
  writeFileSync(join(directory, "docker-compose.yml"), "services: {}\n");
  assert.throws(() => sign(directory, repo.pem, repo), /checksum/);
  cpSync(join(repo.root, "templates", ID, "docker-compose.yml"), join(directory, "docker-compose.yml"));
  repo.write(`releases/${ID}/1/release.json`, "{}");
  assert.throws(() => sign(directory, repo.pem, repo), /release 2 is the next one/);
});

test("the updates an installed app could not survive are refused", (t) => {
  const repo = published(t);
  const refused = (expected, { compose = COMPOSE, config = CONFIG, ...more }) => {
    assert.ok(compose !== COMPOSE || config !== CONFIG || more.steps, String(expected));
    if (compose === COMPOSE) compose += "# new\n";
    repo.template(ID, compose, config, plan({ version: "2.0.0", ...more }));
    assert.match(check(repo)[0].problems.join("\n"), expected);
  };
  const step = (service, more) => ({ service, command: "true", timeoutSeconds: 5, ...more });
  refused(/web uses an image without a digest/, { compose: COMPOSE.replace(IMAGE, "busybox:1") });
  refused(/web uses an image without a digest/, { compose: COMPOSE.replace(IMAGE, `\${IMAGE}@sha256:${"a".repeat(64)}`) });
  refused(/db reaches the server it runs on: a path of the server/, { compose: COMPOSE.replace("other:/data", "/srv:/data") });
  refused(/db reaches the server it runs on: a path of the server/, { compose: COMPOSE.replace("other:/data", "./other.conf:/data") });
  refused(/db reaches the server it runs on: a path of the server/, { compose: COMPOSE.replace("other:/data", "./:/data") });
  refused(/db reaches the server it runs on: a path of the server/, { compose: COMPOSE.replace("other:/data", "../fixed.conf:/data") });
  refused(/db reaches the server it runs on: a path of the server/, { compose: COMPOSE.replace("other:/data", "/fixed.conf:/data") });
  refused(/reaches the server it runs on: privileged/, { compose: COMPOSE.replace(`image: ${IMAGE}`, `image: ${IMAGE}\n    privileged: true`) });
  refused(/volume other is not the app's own/, { compose: COMPOSE.replace("other: {}", "other: {external: true}") });
  refused(/drops or renames service db/, { compose: COMPOSE.replace("  db:", "  database:") });
  refused(/drops or renames volume other/, { compose: COMPOSE.replaceAll("other:", "renamed:") });
  refused(/redefines volume other/, { compose: COMPOSE.replace("other: {}", "other: {name: elsewhere}") });
  refused(/no longer mounts volume other/, { compose: COMPOSE.replace("other:/data", "data:/db") });
  refused(/changes the service, port or path/, { config: CONFIG.replace("8_080", "9090") });
  refused(/changes the service, port or path/, { config: CONFIG.replace('"web"', '"db"') });
  refused(/changes the service, port or path/, { config: CONFIG.replace("8_080", '8080\npath = "/api"') });
  refused(/changes config file secret\.conf/, { config: CONFIG.replace("key ", "token ") });
  refused(/changes config file fixed\.conf/, { config: CONFIG.replace("listen 80", "listen ${domain}") });
  refused(/steps\.before runs in cache/, { steps: { before: [step("cache")], after: [] } });
  refused(/steps\.after runs in cache/, { steps: { before: [], after: [step("cache")] } });
  refused(/steps\.after\[0\]/, { steps: { before: [], after: [step("db", { timeoutSeconds: 0 })] } });
  refused(/unexpected token|invalid|yaml/i, { compose: "services: [" });

  const config = CONFIG.replace("listen 80", "listen 81").replace("[config.env]", '[config.env]\nNEW = "1"');
  const steps = { before: [step("db")], after: [step("cache")] };
  repo.template(ID, COMPOSE.replace('"other:/data"', '"other:/data", "./fixed.conf:/etc/fixed.conf:ro"'), config, plan({ version: "2.0.0" }));
  assert.deepEqual(check(repo)[0].problems, []);
  repo.template(ID, COMPOSE.replace("volumes:\n  data", `  cache:\n    image: ${IMAGE}\nvolumes:\n  data`), config, plan({ version: "2.0.0", steps }));
  assert.deepEqual(check(repo)[0].problems, []);
});

test("the first release is what was installed before the app became managed", (t) => {
  const repo = repository(t);
  const problems = (root = repo.root) => check({ root, keys: repo.keys })[0].problems.join("\n");
  repo.write(`templates/${ID}/docker-compose.yml`, COMPOSE);
  repo.write(`templates/${ID}/template.toml`, CONFIG);
  repo.commit();
  repo.template(ID, COMPOSE, CONFIG, plan());
  assert.equal(problems(), "");
  repo.template(ID, `${COMPOSE}# new\n`, CONFIG, plan());
  assert.match(problems(), /docker-compose\.yml is not the one of HEAD/);
  repo.commit();
  assert.match(problems(), /docker-compose\.yml is not the one of [0-9a-f]{8}/);

  repo.template(ID, COMPOSE, CONFIG, plan());
  repo.commit();
  assert.equal(problems(), "");
  repo.template(ID, `${COMPOSE}# release 2, pushed before release 1 is approved\n`, CONFIG, plan({ version: "2.0.0" }));
  repo.commit();
  assert.match(problems(), /the first release must be the version already installed/);
  assert.throws(() => repo.build(), /the first release must be/);

  repo.git("clone", "-q", "--depth", "1", `file://${repo.root}`, join(repo.root, "shallow"));
  assert.match(problems(join(repo.root, "shallow")), /needs the full git history/);
});

test("a plan says everything the panel needs", (t) => {
  const repo = repository(t);
  const refused = (expected, more) => {
    repo.template(ID, COMPOSE, CONFIG, plan(more));
    assert.match(check(repo)[0].problems.join("\n"), expected);
  };
  refused(/auto: false needs a message/, { auto: false });
  refused(/a text in each of/, { message: { ...message, de: undefined } });
  refused(/a text in each of/, { message: { ...message, xx: "x" } });
  refused(/a text in each of/, { message: { ...message, it: " " } });
  refused(/version must be/, { version: "" });
  refused(/minDeplo must be/, { minDeplo: "latest" });
  refused(/security must be/, { security: "no" });
  refused(/must hold exactly/, { extra: 1 });
  refused(/steps must be/, { steps: { before: [] } });
  refused(/takes no steps/, { steps: { before: [{ service: "db", command: "true", timeoutSeconds: 1 }], after: [] } });
  assert.throws(() => repo.build(), /takes no steps/);
  repo.template(ID, COMPOSE, CONFIG, plan());
  rmSync(join(repo.root, "releases", ID, "check.sh"));
  assert.match(check(repo)[0].problems.join(), /check\.sh is missing/);
});

test("the Store shows what has a release or a line in unsigned.json", (t) => {
  const repo = repository(t);
  const list = (...ids) => repo.write("releases/unsigned.json", ids);
  const refused = (...expected) => {
    const problems = storeProblems(repo.root);
    assert.equal(problems.length, expected.length, problems.join("\n"));
    expected.forEach((pattern, i) => assert.match(problems[i], pattern));
  };
  repo.template(ID, COMPOSE, CONFIG, plan(), "exit 1\n", { name: "Default" });
  repo.write("templates/app/meta.json", { name: "Äpp!" });
  repo.write("templates/other/meta.json", { name: "Other" });
  repo.write("templates/other/default/meta.json", { name: "Default" });
  assert.throws(() => storeProblems(repo.root), /unsigned\.json/);
  repo.write("releases/unsigned.json", {});
  refused(/must be a list/);
  list();
  refused(/^other\/default: .*add releases\/other\/default\/plan\.json/);
  list("other/default");
  refused();
  list("app/default", "other/default");
  refused();
  repo.publish();
  refused(/remove "app\/default": it has a release/);
  list("gone/default", "other/default", "other/default");
  refused(/remove "gone\/default": there is no such variant/, /remove "other\/default": it is there twice/);
  list("other/default");
  repo.write("templates/app/meta.json", { name: "App (formerly Thing)" });
  repo.write("templates/other/default/meta.json", { name: "Lite" });
  refused(/^templates\/app\/meta\.json: .*gives the address "app-formerly-thing": change the name/, /^templates\/other\/default\/meta\.json: .*"lite"/);
});

test("the command line", (t) => {
  const cli = join(import.meta.dirname, "cli.mjs");
  assert.match(spawnSync(process.execPath, [cli, "check"], { encoding: "utf8" }).stdout, /^n8n\/default: /m);
  const repo = repository(t);
  repo.template(ID, COMPOSE, CONFIG, plan());
  const [directory] = repo.build();
  const out = join(directory, "../../..");
  const fails = (args, env, expected) => {
    const { status, stderr } = spawnSync(process.execPath, [cli, ...args], { env: { PATH: process.env.PATH, ...env }, encoding: "utf8" });
    assert.equal(status, 1);
    assert.match(stderr, expected);
    assert.doesNotMatch(stderr, /PRIVATE/);
  };
  fails(["sign", out], {}, /STORE_SIGNING_KEY is empty/);
  fails(["sign", out], { STORE_SIGNING_KEY: repo.pem }, /does not match a committed public key/);
  fails(["verify", repo.keys], {}, /no release in/);
  fails([], {}, /usage/);
});

test("template.toml gives the values a fresh install gets", () => {
  const config = parseConfig(`[variables]
password = "\${password:12}" # shown once
[config]
env = []
[config.env]
A = "\${password}"
B = '\${password}@\${domain}'
C = "\${hash:8}\${unknown}"
[[config.domains]]
serviceName = "api"
port = 1_000
[[config.domains]]
serviceName = "web"
port = 80
path = "/x"
primary = true
[[config.mounts]]
filePath = "a.conf"
content = """
pass \${password}
"""
`);
  const { env, mounts } = generate(config, "d.example");
  assert.match(env.A, /^[\w-]{12}$/);
  assert.equal(env.B, `${env.A}@d.example`);
  assert.match(env.C, /^[0-9a-f]{8}\$\{unknown\}$/);
  assert.equal(mounts[0].content, `pass ${env.A}\n`);
  assert.deepEqual(config.domains.map(({ service, port, path }) => [service, port, path]), [["web", 80, "/x"], ["api", 1000, ""]]);
});
