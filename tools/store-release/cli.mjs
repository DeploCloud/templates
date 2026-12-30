import { appendFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { build, built, check, readRelease, sign, storeProblems } from "./release.mjs";
import { testBuilt } from "./upgrade-test.mjs";

const USAGE = `usage: node tools/store-release/cli.mjs <command>
  check [--tried]      verify every published release and say which apps need a new one;
                       --tried skips what the Store shows, for a copy without the other plan.json files
  build <dir>          write the releases that are needed to <dir>, unsigned
  upgrade-test [<dir> [<i>/<n>]]
                       test the releases in <dir> (part i of n), or the ones that are needed now
  sign <dir>           sign the releases in <dir> with the key in STORE_SIGNING_KEY
  verify <dir>         verify the signed releases in <dir>`;

// How many jobs share the tests: GitHub runs 20 at once, and short ones are cheap to run again.
const JOBS = 40;

const [command, directory, part] = process.argv.slice(2);

function report(results) {
  for (const { id, last, next, plan, problems, notes } of results) {
    const state = next && !problems.length ? `needs release ${next} (${plan.version})` : last ? `at release ${last.release} (${last.version})` : "not published";
    console.log(`${id}: ${state}`);
    for (const note of notes) console.log(`  note: ${note}`);
    for (const problem of problems) console.log(`  refused: ${problem}`);
  }
  return results.every(({ problems }) => !problems.length);
}

async function main() {
  if (command === "check") {
    const results = check();
    const store = directory === "--tried" ? [] : storeProblems();
    for (const problem of store) console.log(`refused: ${problem}`);
    if (!report(results) || store.length) return false;
    const needed = results.filter(({ next }) => next).length;
    const jobs = Math.min(needed, JOBS);
    const parts = Array.from({ length: jobs }, (_, i) => `${i + 1}/${jobs}`);
    if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, `needed=${needed > 0}\nparts=${JSON.stringify(parts)}\n`);
  } else if (command === "build" && directory) {
    for (const release of build(directory)) console.log(release);
  } else if (command === "upgrade-test") {
    const temporary = directory ? null : mkdtempSync(join(tmpdir(), "store-release-"));
    try {
      await testBuilt(directory ? share(found(directory)) : build(temporary));
    } finally {
      if (temporary) rmSync(temporary, { recursive: true });
    }
  } else if (command === "sign" && directory) {
    const pem = process.env.STORE_SIGNING_KEY;
    if (!pem) throw new Error("STORE_SIGNING_KEY is empty");
    for (const release of found(directory)) console.log(`signed ${release}: ${sign(release, pem).version}`);
  } else if (command === "verify" && directory) {
    for (const release of found(directory)) console.log(`verified ${release}: ${readRelease(release).version}`);
  } else throw new Error(USAGE);
  return true;
}

function share(releases) {
  if (!part) return releases;
  const [i, n] = part.split("/").map(Number);
  if (!(i >= 1 && i <= n)) throw new Error(`${part} is not a part, like 1/${JOBS}`);
  return releases.filter((_, at) => at % n === i - 1);
}

function found(directory) {
  const releases = built(directory);
  if (!releases.length) throw new Error(`no release in ${directory}`);
  return releases;
}

try {
  if (!(await main())) process.exitCode = 1;
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
