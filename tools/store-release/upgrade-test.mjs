// Proves that an update keeps the data, and that the copy taken before it still works.
import { execFile, spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";

import { generate } from "./blueprint.mjs";
import { ROOT, readRelease, readStack } from "./release.mjs";

const COPIER = "busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028";
const DOMAIN = "app.example.com";
const PASSED = ["PATH", "HOME", "DOCKER_HOST", "DOCKER_CONFIG", "DOCKER_CONTEXT"];
const system = Object.fromEntries(PASSED.filter((name) => process.env[name]).map((name) => [name, process.env[name]]));
const running = new Set();

function run(command, args, { env = {}, seconds = 600, cwd } = {}) {
  return new Promise((done, fail) => {
    const options = { env: { ...env, ...system }, cwd, timeout: seconds * 1000, killSignal: "SIGKILL", maxBuffer: 64 << 20 };
    execFile(command, args, options, (error, stdout, stderr) => {
      if (!error) return done(stdout);
      const why = error.killed ? `took more than ${seconds} s` : `exited with ${error.code}`;
      fail(new Error(`${command} ${args.join(" ")} ${why}\n${stdout}${stderr}`.trim()));
    });
  });
}

function remove(project) {
  spawnSync("docker", ["compose", "-p", project, "down", "-v", "--remove-orphans", "-t", "5"], { env: system });
  const own = ["-q", "-f", `label=com.docker.compose.project=${project}`];
  const volumes = spawnSync("docker", ["volume", "ls", ...own], { env: system, encoding: "utf8" }).stdout.split("\n").filter(Boolean);
  if (volumes.length) spawnSync("docker", ["volume", "rm", ...volumes], { env: system });
  running.delete(project);
}

for (const signal of ["SIGINT", "SIGTERM"])
  process.once(signal, () => {
    for (const project of running) remove(project);
    process.exit(1);
  });

// One installed app: a compose project with the variables and config files Deplo would give it.
class App {
  constructor(project, directory, checks) {
    Object.assign(this, { project, directory, checks, env: {}, files: new Map() });
    running.add(project);
  }

  log(message) {
    console.log(`  ${this.project}: ${message}`);
  }

  compose(args, options = {}) {
    const files = ["compose.yml", "override.yml"].flatMap((name) => ["-f", join(this.directory, name)]);
    const all = ["compose", "--project-directory", this.directory, "-p", this.project, ...files, ...args];
    return run("docker", all, { env: this.env, cwd: this.directory, ...options });
  }

  // Like the panel: a variable that exists keeps its value, and so does a config file that has not changed.
  install(stack) {
    const fresh = generate(stack.blueprint, DOMAIN);
    this.env = { ...fresh.env, ...this.env };
    mkdirSync(this.directory, { recursive: true });
    for (const { path, content, source } of fresh.mounts) {
      if (this.files.get(path) === source) continue;
      const file = resolve(this.directory, path);
      if (!file.startsWith(join(this.directory, "/"))) throw new Error(`config file ${path} leaves the app's folder`);
      mkdirSync(dirname(file), { recursive: true });
      writeFileSync(file, content);
      this.files.set(path, source);
    }
    this.route = stack.blueprint.domains[0];
    writeFileSync(join(this.directory, "compose.yml"), stack.compose);
    writeFileSync(join(this.directory, "override.yml"), this.override(stack.services));
  }

  // What Deplo changes in a stack: every variable reaches every service, a starting service is probed each second.
  override(services) {
    const lines = Object.entries(services).flatMap(([name, service]) => {
      const missing = Object.keys(this.env).filter((key) => !Object.hasOwn(service.environment ?? {}, key));
      const ports = name === this.route.service ? `!override ["127.0.0.1::${this.route.port}"]` : "!reset []";
      const probe = service.healthcheck?.start_period && !service.healthcheck.start_interval;
      return [
        `  ${JSON.stringify(name)}:`,
        `    container_name: !reset null`,
        `    ports: ${ports}`,
        `    environment: ${JSON.stringify(Object.fromEntries(missing.map((key) => [key, null])))}`,
        ...(probe ? [`    healthcheck: {start_interval: 1s}`] : []),
      ];
    });
    return `services:\n${lines.join("\n")}\n`;
  }

  async containers() {
    const ids = (await this.compose(["ps", "-aq"])).split("\n").filter(Boolean);
    return ids.length ? JSON.parse(await run("docker", ["inspect", ...ids])) : [];
  }

  async start() {
    this.log("starting");
    await this.compose(["up", "-d", "--remove-orphans", "--quiet-pull"], { seconds: 1200 });
    const address = await this.compose(["port", this.route.service, String(this.route.port)]);
    this.url = `http://${address.trim()}`;
    const deadline = Date.now() + 600_000;
    for (let waiting; ; await sleep(500)) {
      waiting = await this.waiting();
      if (!waiting) break;
      if (Date.now() > deadline) throw new Error(`${this.project} is not healthy after 10 minutes: ${waiting}`);
    }
    await this.steady();
    this.log("healthy");
  }

  // Why the app is not healthy yet, or null. A service that did its work and left is fine.
  async waiting() {
    for (const { Config, State, HostConfig } of await this.containers()) {
      const name = Config.Labels["com.docker.compose.service"];
      const left = State.Status === "exited" && State.ExitCode === 0;
      if (State.Status === "exited" && !left && HostConfig.RestartPolicy.Name === "no")
        throw new Error(`${name} exited with ${State.ExitCode}`);
      if (!left && State.Status !== "running") return `${name} is ${State.Status} (${State.ExitCode})`;
      if (!left && State.Health && State.Health.Status !== "healthy") return `${name} is ${State.Health.Status}`;
    }
    const answer = await fetch(this.url, { redirect: "manual", signal: AbortSignal.timeout(5000) }).catch(() => null);
    return answer && answer.status < 500 ? null : `${this.url} answers ${answer?.status ?? "nothing"}`;
  }

  async steady() {
    const restarts = async () => (await this.containers()).map(({ Id, RestartCount }) => Id + RestartCount).join();
    const before = await restarts();
    await sleep(3000);
    const waiting = await this.waiting();
    if (waiting || before !== (await restarts())) throw new Error(`${this.project} does not stay up: ${waiting ?? "a service restarted"}`);
  }

  async steps(steps, when) {
    for (const { service, command, timeoutSeconds } of steps) {
      this.log(`${when} step in ${service}: ${command}`);
      await this.compose(["exec", "-T", service, "sh", "-lc", command], { seconds: timeoutSeconds });
    }
  }

  check(what) {
    this.log(`check.sh ${what}`);
    return run("sh", [this.checks, what, this.url, this.project], { seconds: 300 });
  }

  async stop() {
    this.log("stopping");
    await this.compose(["down"]);
  }

  // The same app again, on a copy of everything it has written.
  async copy(project) {
    const twin = new App(project, `${this.directory}-copy`, this.checks);
    Object.assign(twin, { env: { ...this.env }, files: new Map(this.files), route: this.route });
    mkdirSync(twin.directory);
    const label = `label=com.docker.compose.project=${this.project}`;
    const volumes = (await run("docker", ["volume", "ls", "-q", "-f", label])).split("\n").filter(Boolean);
    const pairs = [[this.directory, twin.directory]];
    for (const volume of volumes) {
      const [{ Labels }] = JSON.parse(await run("docker", ["volume", "inspect", volume]));
      const key = Labels["com.docker.compose.volume"];
      const labels = ["--label", `com.docker.compose.project=${project}`, "--label", `com.docker.compose.volume=${key}`];
      await run("docker", ["volume", "create", ...labels, `${project}_${key}`]);
      pairs.push([volume, `${project}_${key}`]);
    }
    const mounts = pairs.flatMap(([from, to], i) => ["-v", `${from}:/from/${i}:ro`, "-v", `${to}:/to/${i}`]);
    await run("docker", ["run", "--rm", "--name", `${project}-copy`, ...mounts, COPIER, "cp", "-a", "/from/.", "/to/"]);
    return twin;
  }

  logs() {
    return this.compose(["logs", "--no-color", "--tail", "60"]).catch((error) => error.message);
  }
}

async function failing(app, work) {
  try {
    await work();
  } catch (error) {
    throw new Error(`${error.message}\n--- last logs of ${app.project}\n${await app.logs()}`);
  }
}

// `built` and `previous` are release directories; `previous` null means release 1, which is started and seeded.
export async function upgradeTest(built, previous, checks) {
  const release = readRelease(built, null);
  const work = mkdtempSync(join(tmpdir(), "managedtest-"));
  const project = `managedtest-${release.template}-${release.variant}-${randomBytes(3).toString("hex")}`;
  const app = new App(project, join(work, "app"), resolve(checks));
  let twin;
  try {
    const next = readStack(built);
    const first = previous ? readStack(previous) : next;
    app.install(first);
    await failing(app, async () => {
      await app.start();
      const blind = await app.check("verify").then(() => true, () => false);
      if (blind) throw new Error("check.sh verify passes on an empty app, so it proves nothing");
      await app.check("seed");
      await app.check("verify");
    });
    if (!previous) return;
    await app.stop();
    twin = await app.copy(`${project}-back`);
    const forward = failing(app, async () => {
      if (release.steps.before.length) {
        await app.start();
        await app.steps(release.steps.before, "before");
        await app.stop();
      }
      app.install(next);
      await app.start();
      await app.steps(release.steps.after, "after");
      await app.steady();
      await app.check("verify");
      await app.steady();
    });
    const back = failing(twin, async () => {
      twin.install(first);
      await twin.start();
      await twin.check("verify");
    });
    const failures = (await Promise.allSettled([forward, back])).filter(({ status }) => status === "rejected");
    if (failures.length) throw new Error(failures.map(({ reason }) => reason.message).join("\n\n"));
  } finally {
    remove(project);
    if (twin) remove(twin.project);
    // A container may have written there as root.
    spawnSync("docker", ["run", "--rm", "-v", `${work}:/work`, COPIER, "sh", "-c", "rm -rf /work/*"], { env: system });
    rmSync(work, { recursive: true, force: true });
  }
}

export async function testBuilt(directories, root = ROOT) {
  for (const directory of directories) {
    const { template, variant, release, version } = readRelease(directory, null);
    const home = join(root, "releases", template, variant);
    console.log(`${template}/${variant} release ${release} (${version})`);
    const started = Date.now();
    await upgradeTest(directory, release > 1 ? join(home, String(release - 1)) : null, join(home, "check.sh"));
    console.log(`  passed in ${Math.round((Date.now() - started) / 1000)} s`);
  }
}
