import { execFileSync } from "node:child_process";
import { createHash, createPrivateKey, createPublicKey, randomUUID, sign as ed25519Sign, verify as ed25519Verify } from "node:crypto";
import { cpSync, existsSync, globSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { basename, dirname, join } from "node:path";

import { parseConfig } from "./blueprint.mjs";

export const ROOT = join(import.meta.dirname, "../..");
export const KEYS = join(import.meta.dirname, "keys");
const FILES = ["docker-compose.yml", "template.toml"];
const LOCALES = ["en", "it", "es", "de", "fr", "pt-BR"];
const SLUG = /^[a-z0-9]+(-[a-z0-9]+)*$/;
const NUMBER = /^[1-9][0-9]{0,5}$/;
const DATE = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/;

const digest = (bytes) => `sha256:${createHash("sha256").update(bytes).digest("hex")}`;
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const object = (value) => value !== null && typeof value === "object" && !Array.isArray(value);

function json(file) {
  try {
    return JSON.parse(readFileSync(file, "utf8"));
  } catch (error) {
    throw new Error(`${file}: ${error.message}`);
  }
}

// The release numbers in <root>/releases/<variant>, in order. Anything else but the two hand-written files is an error.
function numbers(directory) {
  if (!existsSync(directory)) return [];
  const names = readdirSync(directory).filter((name) => name !== "plan.json" && name !== "check.sh");
  const odd = names.filter((name) => !NUMBER.test(name));
  if (odd.length) throw new Error(`unexpected ${odd.join(", ")}`);
  const found = names.map(Number).sort((a, b) => a - b);
  if (found.some((number, i) => number !== i + 1)) throw new Error(`skips a number: ${found.join(", ")}`);
  return found;
}

export function managed(root = ROOT) {
  return globSync("releases/*/*/plan.json", { cwd: root })
    .map((file) => file.split(/[\\/]/).slice(1, 3).join("/"))
    .sort();
}

// Where a stack's relative paths point. Random, so that no absolute path can pass for one of them.
const HOME = `/${randomUUID()}`;

export function readStack(directory) {
  const [compose, config] = FILES.map((name) => readFileSync(join(directory, name)));
  const model = JSON.parse(
    execFileSync(
      "docker",
      ["compose", "--profile", "*", "-p", "x", "--project-directory", HOME, "-f", "-", "config", "--format", "json", "--no-interpolate", "--no-env-resolution"],
      { input: compose, stdio: ["pipe", "pipe", "pipe"] },
    ),
  );
  return {
    compose,
    config,
    services: model.services ?? {},
    volumes: model.volumes ?? {},
    blueprint: parseConfig(config.toString()),
  };
}

function stepProblems(steps, name) {
  if (!Array.isArray(steps)) return [`steps.${name} must be a list`];
  return steps.flatMap((step, i) => {
    const good =
      object(step) &&
      same(Object.keys(step).sort(), ["command", "service", "timeoutSeconds"]) &&
      typeof step.service === "string" &&
      typeof step.command === "string" &&
      step.command.trim() !== "" &&
      Number.isInteger(step.timeoutSeconds) &&
      step.timeoutSeconds > 0 &&
      step.timeoutSeconds <= 86400;
    return good ? [] : [`steps.${name}[${i}] must be {service, command, timeoutSeconds: 1 to 86400}`];
  });
}

// What plan.json and release.json have in common.
function planProblems(plan) {
  if (!object(plan)) return ["must be an object"];
  const problems = [];
  const text = (value, pattern) => typeof value === "string" && pattern.test(value);
  if (!text(plan.version, /^\S(.{0,62}\S)?$/)) problems.push("version must be 1 to 64 characters");
  if (!text(plan.minDeplo, /^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$/)) problems.push("minDeplo must be a Deplo version");
  if (typeof plan.auto !== "boolean") problems.push("auto must be true or false");
  if (typeof plan.security !== "boolean") problems.push("security must be true or false");
  if (plan.message !== null) {
    const complete =
      object(plan.message) &&
      same(Object.keys(plan.message).sort(), LOCALES.toSorted()) &&
      Object.values(plan.message).every((message) => typeof message === "string" && message.trim() !== "");
    if (!complete) problems.push(`message must be null or a text in each of ${LOCALES.join(", ")}`);
  } else if (plan.auto === false) problems.push("auto: false needs a message that says what the update asks");
  if (!object(plan.steps) || !same(Object.keys(plan.steps).sort(), ["after", "before"]))
    problems.push("steps must be {before, after}");
  else problems.push(...stepProblems(plan.steps.before, "before"), ...stepProblems(plan.steps.after, "after"));
  return problems;
}

const PLAN = ["auto", "message", "minDeplo", "security", "steps", "version"];
const RELEASE = [...PLAN, "files", "publishedAt", "release", "template", "type", "variant"].sort();

// Signed files run on every server that has the app: none of them may leave its containers.
const HOST_KEYS = ["privileged", "cap_add", "devices", "device_cgroup_rules", "cgroup_parent", "network_mode", "pid", "ipc", "uts", "userns_mode", "ports", "build"];

const mountedVolumes = (stack) =>
  new Set(Object.values(stack.services).flatMap((service) => (service.volumes ?? []).map((volume) => volume.type === "volume" && volume.source)));
// A [[config.mounts]] file, or a folder of them: Deplo writes those in the app's own folder.
const ownFile = (stack, { type, source }) =>
  type === "bind" &&
  source.startsWith(`${HOME}/`) &&
  stack.blueprint.mounts.some(({ path }) => `${join(HOME, path)}/`.startsWith(`${source}/`));
const routes = (stack) => stack.blueprint.domains.map(({ service, port, path }) => ({ service, port, path }));

// Why `next` cannot follow `previous`, the last published stack (null for release 1).
export function refusals(plan, next, previous) {
  const problems = [];
  for (const [name, service] of Object.entries(next.services))
    if (service.build || !/^[^$]+@sha256:[0-9a-f]{64}$/.test(service.image ?? ""))
      problems.push(`service ${name} uses an image without a digest`);
  for (const [name, service] of Object.entries(next.services)) {
    const ways = HOST_KEYS.filter((key) => service[key] !== undefined);
    if (service.security_opt?.some((option) => !/^no-new-privileges(:true)?$/.test(option))) ways.push("security_opt");
    if (service.volumes?.some((volume) => volume.type !== "volume" && volume.type !== "tmpfs" && !ownFile(next, volume))) ways.push("a path of the server");
    if (ways.length) problems.push(`service ${name} reaches the server it runs on: ${ways.join(", ")}`);
  }
  for (const [name, volume] of Object.entries(next.volumes))
    if (volume?.external || volume?.driver_opts || (volume?.name && volume.name !== `x_${name}`)) problems.push(`volume ${name} is not the app's own`);
  if (!next.blueprint.domains.length) problems.push("template.toml routes no service");
  for (const { service } of next.blueprint.domains)
    if (!next.services[service]) problems.push(`template.toml routes ${service}, which is not a service`);
  for (const { service } of plan.steps.after)
    if (!next.services[service]) problems.push(`steps.after runs in ${service}, which is not a service of this release`);
  if (!previous) {
    if (plan.steps.before.length || plan.steps.after.length) problems.push("the first release has nothing to update: it takes no steps");
    return problems;
  }
  for (const { service } of plan.steps.before)
    if (!previous.services[service]) problems.push(`steps.before runs in ${service}, which is not a service of the previous release`);
  for (const name of Object.keys(previous.services))
    if (!next.services[name]) problems.push(`drops or renames service ${name}`);
  const mounted = mountedVolumes(next);
  for (const [name, volume] of Object.entries(previous.volumes)) {
    if (!next.volumes[name]) problems.push(`drops or renames volume ${name}`);
    else if (!same(next.volumes[name], volume)) problems.push(`redefines volume ${name}`);
    else if (mountedVolumes(previous).has(name) && !mounted.has(name)) problems.push(`no longer mounts volume ${name}`);
  }
  if (!same(routes(previous), routes(next))) problems.push("changes the service, port or path of a [[config.domains]]");
  const files = (stack) => new Map(stack.blueprint.mounts.map(({ path, content }) => [path, content]));
  const [before, after] = [files(previous), files(next)];
  for (const path of new Set([...before.keys(), ...after.keys()])) {
    const texts = [before.get(path), after.get(path)];
    if (texts[0] !== texts[1] && texts.some((text) => text?.includes("${")))
      problems.push(`changes config file ${path}, which holds a generated value`);
  }
  return problems;
}

// Reads a published or built release; throws unless it is whole. `keys` null skips the signature.
export function readRelease(directory, keys = KEYS) {
  const [template, variant, number] = directory.split(/[\\/]/).slice(-3);
  const raw = readFileSync(join(directory, "release.json"));
  if (keys) {
    const encoded = readFileSync(join(directory, "release.sig"), "utf8").trim();
    const signature = Buffer.from(encoded, "base64");
    if (signature.toString("base64") !== encoded || !publicKeys(keys).some((key) => ed25519Verify(null, raw, key, signature)))
      throw new Error(`${directory}: the signature is not valid`);
  }
  const release = json(join(directory, "release.json"));
  const problems = object(release) ? planProblems(release) : ["must be an object"];
  if (!same(Object.keys(release).sort(), RELEASE)) problems.push(`must hold exactly ${RELEASE.join(", ")}`);
  if (release.type !== "deplo-store-release") problems.push("type must be deplo-store-release");
  if (release.template !== template || release.variant !== variant || String(release.release) !== number)
    problems.push("describes another release");
  if (!(release.publishedAt === null && !keys) && !DATE.test(release.publishedAt)) problems.push("publishedAt must be a UTC time");
  if (!same(release.files, Object.fromEntries(FILES.map((name) => [name, digest(readFileSync(join(directory, name)))]))))
    problems.push("a file does not match its checksum");
  if (problems.length) throw new Error(`${directory}/release.json: ${problems.join("; ")}`);
  return release;
}

function publicKeys(directory) {
  return readdirSync(directory)
    .filter((name) => name.endsWith(".pub"))
    .map((name) => createPublicKey(readFileSync(join(directory, name))));
}

// Release 1 is how Deplo recognises the apps already installed, so it must be what they got: the files main
// served before the app became managed. A template that is new with its plan.json has no such apps.
function adoptionProblems(root, id) {
  const git = (...args) => execFileSync("git", ["-C", root, ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
  if (git("rev-parse", "--is-shallow-repository") === "true") return ["the first release needs the full git history"];
  const added = git("log", "-1", "--first-parent", "-m", "--diff-filter=A", "--format=%H %P", "--", `releases/${id}/plan.json`);
  const before = added ? added.split(" ")[1] : "HEAD";
  if (!before) return [];
  return FILES.filter((name) => {
    const path = `templates/${id}/${name}`;
    const served = git("ls-tree", "--format=%(objectname)", before, "--", path);
    return served && served !== git("hash-object", "--no-filters", path);
  }).map((name) => `the first release must be the version already installed: ${name} is not the one of ${before.slice(0, 8)}`);
}

// Apps taken out of the Store. Their releases stay: who installed one still needs them to go back.
function retired(root) {
  return globSync("releases/*/*/*/release.json", { cwd: root })
    .map((file) => file.split(/[\\/]/).slice(1, 3).join("/"))
    .filter((id, i, ids) => ids.indexOf(id) === i && !existsSync(join(root, "releases", id, "plan.json")) && !existsSync(join(root, "templates", id)))
    .sort();
}

// Every published release, verified, plus what is ready to publish.
export function check({ root = ROOT, keys = KEYS } = {}) {
  const gone = retired(root).map((id) => {
    const result = { id, last: null, next: null, plan: null, problems: [], notes: ["no longer in the Store"] };
    try {
      const directory = join(root, "releases", id);
      result.last = numbers(directory).map((number) => readRelease(join(directory, String(number)), keys)).at(-1);
    } catch (error) {
      result.problems.push(error.message);
    }
    return result;
  });
  const kept = managed(root).map((id) => {
    const directory = join(root, "releases", id);
    const result = { id, last: null, next: null, plan: null, problems: [], notes: [] };
    try {
      if (!id.split("/").every((slug) => SLUG.test(slug))) throw new Error("is not <template>/<variant>");
      if (!existsSync(join(directory, "check.sh"))) result.problems.push("check.sh is missing");
      const published = numbers(directory).map((number) => readRelease(join(directory, String(number)), keys));
      const last = published.at(-1) ?? null;
      const plan = json(join(directory, "plan.json"));
      Object.assign(result, { last, plan });
      result.problems.push(...planProblems(plan).map((problem) => `plan.json: ${problem}`));
      if (object(plan) && !same(Object.keys(plan).sort(), PLAN)) result.problems.push(`plan.json must hold exactly ${PLAN.join(", ")}`);
      const source = join(root, "templates", id);
      const files = Object.fromEntries(FILES.map((name) => [name, digest(readFileSync(join(source, name)))]));
      if (last && same(files, last.files)) {
        if (plan.version !== last.version) result.notes.push(`plan.json names ${plan.version}, but the template has not changed`);
        return result;
      }
      result.next = (last?.release ?? 0) + 1;
      if (published.some(({ version }) => version === plan.version))
        result.problems.push(`the files changed, but version ${plan.version} is already published`);
      if (result.problems.length) return result;
      if (!last) result.problems.push(...adoptionProblems(root, id));
      const previous = last && readStack(join(directory, String(last.release)));
      result.problems.push(...refusals(plan, readStack(source), previous));
      if (last && plan.steps.before.length + plan.steps.after.length && same(plan.steps, last.steps))
        result.notes.push(`the steps are those of release ${last.release}: remove them unless every update needs them`);
    } catch (error) {
      result.problems.push(error.stderr?.toString().trim() || error.message);
    }
    return result;
  });
  return [...kept, ...gone];
}

// The address the catalog service gives a template or variant: it comes from the name, not from the folder.
const slug = (name) =>
  name
    .normalize("NFKD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");

// The Store shows a variant once it has a release, or when releases/unsigned.json lists it.
export function storeProblems(root = ROOT) {
  const unsigned = json(join(root, "releases/unsigned.json"));
  if (!Array.isArray(unsigned) || !unsigned.every((id) => typeof id === "string")) return ["releases/unsigned.json must be a list of <template>/<variant>"];
  const folders = (pattern) => globSync(pattern, { cwd: join(root, "templates") }).map((file) => dirname(file).replaceAll("\\", "/")).sort();
  const variants = folders("*/*/meta.json");
  const plans = managed(root);
  const problems = [];
  for (const folder of [...folders("*/meta.json"), ...variants]) {
    const { name } = json(join(root, "templates", folder, "meta.json"));
    const found = slug(String(name));
    if (found !== basename(folder))
      problems.push(`templates/${folder}/meta.json: the name "${name}" gives the address "${found}": change the name, or rename the folder to "${found}"`);
  }
  for (const id of variants)
    if (!plans.includes(id) && !unsigned.includes(id))
      problems.push(`${id}: the Store would never show it: add releases/${id}/plan.json, or its line in releases/unsigned.json if it cannot be managed`);
  for (const [i, id] of unsigned.entries()) {
    const remove = `releases/unsigned.json: remove "${id}"`;
    if (unsigned.indexOf(id) !== i) problems.push(`${remove}: it is there twice`);
    else if (!variants.includes(id)) problems.push(`${remove}: there is no such variant`);
    else if (globSync(`releases/${id}/*/release.json`, { cwd: root }).length) problems.push(`${remove}: it has a release`);
  }
  return problems;
}

// Writes <out>/<template>/<variant>/<n>/ for every variant that needs a release. `sign` dates them.
export function build(out, { root = ROOT, keys = KEYS } = {}) {
  const results = check({ root, keys });
  const broken = results.filter(({ problems }) => problems.length);
  if (broken.length) throw new Error(broken.map(({ id, problems }) => `${id}: ${problems.join("; ")}`).join("\n"));
  return results
    .filter(({ next }) => next)
    .map(({ id, next, plan }) => {
      const directory = join(out, id, String(next));
      mkdirSync(directory, { recursive: true });
      for (const name of FILES) cpSync(join(root, "templates", id, name), join(directory, name));
      const [template, variant] = id.split("/");
      const { version, minDeplo, auto, security, message, steps } = plan;
      const release = {
        type: "deplo-store-release",
        ...{ template, variant, release: next, version, minDeplo, publishedAt: null, auto, security, message, steps },
        files: Object.fromEntries(FILES.map((name) => [name, digest(readFileSync(join(directory, name)))])),
      };
      writeFileSync(join(directory, "release.json"), `${JSON.stringify(release, null, 2)}\n`);
      return directory;
    });
}

export const built = (directory) =>
  globSync("*/*/*/release.json", { cwd: directory })
    .sort()
    .map((file) => join(directory, file, ".."));

export function sign(directory, pem, { root = ROOT, keys = KEYS, now = new Date() } = {}) {
  const key = createPrivateKey(pem);
  const own = createPublicKey(key).export({ type: "spki", format: "der" });
  if (!publicKeys(keys).some((known) => known.export({ type: "spki", format: "der" }).equals(own)))
    throw new Error("the signing key does not match a committed public key");
  if (existsSync(join(directory, "release.sig"))) throw new Error(`${directory} is already signed`);
  const release = readRelease(directory, null);
  const published = numbers(join(root, "releases", release.template, release.variant));
  if (release.release !== published.length + 1)
    throw new Error(`${directory}: release ${published.length + 1} is the next one of ${release.template}/${release.variant}`);
  // The days an update waits count from here: an approval can come long after the test.
  const raw = Buffer.from(`${JSON.stringify({ ...release, publishedAt: now.toISOString() }, null, 2)}\n`);
  writeFileSync(join(directory, "release.json"), raw);
  writeFileSync(join(directory, "release.sig"), ed25519Sign(null, raw, key).toString("base64"));
  return readRelease(directory, keys);
}
