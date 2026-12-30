import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { join } from "node:path";
import { describe, test } from "node:test";

import { plan, repository } from "./fixtures.mjs";
import { testBuilt } from "./upgrade-test.mjs";

const BUSYBOX = "busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028";
const POSTGRES = {
  17: "postgres:17.12-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325",
  18: "postgres:18.7-alpine@sha256:8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5",
};
const CONFIG = `[[config.domains]]
serviceName = "web"
port = 8080
[config.env]
PASSWORD = "\${password:16}"
`;

// Serves /www; the note is written where the app keeps its data.
const web = (volume, folder = "/www") => `services:
  web:
    image: ${BUSYBOX}
    init: true
    command: [sh, -c, "mkdir -p ${folder} && echo up > ${folder}/index.html && exec httpd -f -p 8080 -h ${folder}"]
    volumes: ["${volume}"]
volumes:
  data: {}
`;
const note = (folder = "/www") => `set -eu
case $1 in
  seed) docker exec "$3-web-1" sh -c 'echo "$PASSWORD kept" > ${folder}/note' ;;
  verify) wget -qO- "$2/note" | grep -qxF -- "$(docker exec "$3-web-1" printenv PASSWORD) kept" ;;
esac
`;

async function update(t, id, [first, second], checks, more = {}) {
  const repo = repository(t);
  repo.template(`${id}/default`, first, CONFIG, plan(), checks);
  repo.publish();
  repo.template(`${id}/default`, second, CONFIG, plan({ version: "2.0.0", ...more }), checks);
  await testBuilt(repo.build(), repo.root);
}

const left = () =>
  [["ps", "-aq"], ["volume", "ls", "-q"], ["network", "ls", "-q"]].flatMap((args) =>
    execFileSync("docker", [...args, "--filter", "name=managedtest-fixture"], { encoding: "utf8" }).split("\n").filter(Boolean),
  );

describe("upgrade test", { concurrency: true }, () => {
  test("passes when the data is kept", (t) => update(t, "fixture-kept", [web("data:/www"), `${web("data:/www")}# new\n`], note()));

  test("fails when the new version looks for its data elsewhere", (t) =>
    assert.rejects(update(t, "fixture-lost", [web("data:/www"), web("data:/old")], note()), (error) => {
      assert.match(error.message, /check\.sh verify http:\S+ managedtest-fixture-lost-default-\w+ exited with 1/);
      assert.doesNotMatch(error.message, /-back/);
      return true;
    }));

  test("fails when the copy misses data the app keeps outside its volumes", (t) =>
    assert.rejects(update(t, "fixture-outside", [web("data:/data"), `${web("data:/data")}# new\n`], note()), /verify http:\S+ managedtest-\S+-back exited with 1/));

  test("fails when the new version only starts on the data of the old one", (t) => {
    const next = web("data:/www").replace("mkdir -p", "[ -f /www/index.html ] || exit 1; mkdir -p");
    return assert.rejects(update(t, "fixture-fresh", [web("data:/www"), next], note()), /installed from nothing: web exited with 1/);
  });

  test("fails when verify proves nothing", async (t) => {
    const repo = repository(t);
    repo.template("fixture-blind/default", web("data:/www"), CONFIG, plan(), "exit 0\n");
    await assert.rejects(testBuilt(repo.build(), repo.root), /passes on an empty app/);
  });

  const first = async (t, id, compose, checks, config = CONFIG, meta = {}) => {
    const repo = repository(t);
    repo.template(`${id}/default`, compose, config, plan(), checks, meta);
    await testBuilt(repo.build(), repo.root);
  };
  test("a first release passes when a deploy keeps the data", (t) => first(t, "fixture-first", web("data:/www"), note()));
  test("gives an app the .env file its services read", (t) =>
    first(t, "fixture-env", web("data:/www").replace("    init: true\n", "    init: true\n    env_file: .env\n"), note()));
  test("finds an app that starts again, on another port, before it works", (t) => {
    const twice = web("data:/www").replace("    init: true\n", "    init: true\n    restart: unless-stopped\n").replace("mkdir -p", "[ -f /www/tried ] || { touch /www/tried; sleep 4; exit 1; }; mkdir -p");
    return first(t, "fixture-again", twice, note());
  });
  test("fails when a first release keeps data in the container", (t) =>
    assert.rejects(first(t, "fixture-container", web("data:/data"), note()), /verify http:\S+ managedtest-\S+ exited with 1/));
  test("passes for an app that keeps nothing", (t) =>
    first(t, "fixture-nothing", web("data:/www").replace(/    volumes: .*\n/, "").replace(/volumes:\n  data: {}\n/, ""), 'wget -qO- "$2/" | grep -qx up\n'));
  test("fails when the app writes in a config file", (t) =>
    assert.rejects(
      first(
        t,
        "fixture-config",
        web("data:/www").replace('"data:/www"', '"data:/www", "./app.conf:/app.conf"'),
        note().replace("/note' ;;", "/note; echo mine >> /app.conf' ;;"),
        `${CONFIG}[[config.mounts]]\nfilePath = "app.conf"\ncontent = """shipped\n"""\n`,
      ),
      /writes in its config file app\.conf/,
    ));

  const asks = { inputs: [{ env: "SITE" }] };
  const site = (answer) => `[ "$1" != inputs ] || { echo "${answer}"; exit; }\n[ "$(docker exec "$3-web-1" printenv SITE)" = kept.example.com ]\n${note()}`;
  test("gives an app the values its user types", (t) =>
    first(t, "fixture-input", web("data:/www"), site("SITE=kept.example.com"), `${CONFIG}SITE = ""\n`, asks));
  test("fails when check.sh leaves out one of them", (t) =>
    assert.rejects(first(t, "fixture-noinput", web("data:/www"), site("OTHER=1"), `${CONFIG}SITE = ""\n`, asks), /gives no SITE/));

  // Postgres 18 does not read the files of 17: the content has to be dumped before and loaded after.
  const database = (major, volumes) => `services:
  web:
    image: ${BUSYBOX}
    init: true
    command: [httpd, -f, -p, "8080"]
  db:
    image: ${POSTGRES[major]}
    environment: {POSTGRES_PASSWORD: "\${PASSWORD}"}
    volumes: ${JSON.stringify(volumes)}
    healthcheck:
      test: [CMD, pg_isready, -h, 127.0.0.1, -U, postgres]
      interval: 5s
      start_period: 60s
volumes:
  data: {}
${major === 18 ? "  data18: {}\n" : ""}`;
  const stacks = [database(17, ["data:/var/lib/postgresql/data"]), database(18, ["data:/old", "data18:/var/lib/postgresql"])];
  const row = `set -eu
sql() { docker exec "$1-db-1" psql -h 127.0.0.1 -U postgres -v ON_ERROR_STOP=1 -tAc "$2"; }
case $1 in
  seed) sql "$3" "CREATE TABLE notes AS SELECT 'kept' AS text" ;;
  verify) [ "$(sql "$3" "SELECT text FROM notes")" = kept ] ;;
esac
`;
  const step = (command) => [{ service: "db", command, timeoutSeconds: 60 }];
  const steps = {
    before: step("pg_dump -U postgres -f /var/lib/postgresql/data/dump.sql postgres"),
    after: step("psql -q -U postgres -v ON_ERROR_STOP=1 -f /old/dump.sql postgres"),
  };
  test("runs the steps before and after", (t) => update(t, "fixture-steps", stacks, row, { steps }));
  test("fails without the steps a release needs", (t) =>
    assert.rejects(update(t, "fixture-nosteps", stacks, row), /relation "notes" does not exist/));
  test("fails when a step fails", (t) =>
    assert.rejects(update(t, "fixture-badstep", stacks, row, { steps: { ...steps, after: step("exit 7") } }), /sh -lc exit 7 exited with 7/));
  test("stops a step that takes too long", (t) =>
    assert.rejects(
      update(t, "fixture-slow", [web("data:/www"), `${web("data:/www")}# new\n`], note(), {
        steps: { before: [{ service: "web", command: "sleep 60", timeoutSeconds: 1 }], after: [] },
      }),
      /sleep 60 took more than 1 s/,
    ));
});

test("nothing is left behind", () => assert.deepEqual(left(), []));
