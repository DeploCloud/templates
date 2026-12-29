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
  verify) wget -qO- "$2/note" | grep -qx "$(docker exec "$3-web-1" printenv PASSWORD) kept" ;;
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

  test("fails when verify proves nothing", async (t) => {
    const repo = repository(t);
    repo.template("fixture-blind/default", web("data:/www"), CONFIG, plan(), "exit 0\n");
    await assert.rejects(testBuilt(repo.build(), repo.root), /passes on an empty app/);
  });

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
