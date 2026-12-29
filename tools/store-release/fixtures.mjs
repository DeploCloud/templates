// A throwaway copy of the repository's layout, with a signing key of its own.
import { execFileSync } from "node:child_process";
import { generateKeyPairSync } from "node:crypto";
import { cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";

import { build, sign } from "./release.mjs";

export const plan = (more = {}) => ({
  version: "1.0.0",
  minDeplo: "1.0.0-rc.11",
  auto: true,
  security: false,
  message: null,
  steps: { before: [], after: [] },
  ...more,
});

export const message = Object.fromEntries(["en", "it", "es", "de", "fr", "pt-BR"].map((locale) => [locale, `Read this (${locale})`]));

export function repository(test) {
  const root = mkdtempSync(join(tmpdir(), "managedtest-repo-"));
  test.after(() => rmSync(root, { recursive: true, force: true }));
  const { publicKey, privateKey } = generateKeyPairSync("ed25519");
  const pem = privateKey.export({ type: "pkcs8", format: "pem" });
  const keys = join(root, "keys");
  let builds = 0;
  const repo = {
    root,
    keys,
    pem,
    write(path, text) {
      mkdirSync(dirname(join(root, path)), { recursive: true });
      writeFileSync(join(root, path), typeof text === "string" ? text : JSON.stringify(text));
    },
    // The template's files and the plan for its next release.
    template(id, compose, config, next, checks = "exit 1\n", meta = {}) {
      repo.write(`templates/${id}/meta.json`, meta);
      repo.write(`templates/${id}/docker-compose.yml`, compose);
      repo.write(`templates/${id}/template.toml`, config);
      repo.write(`releases/${id}/plan.json`, next);
      repo.write(`releases/${id}/check.sh`, checks);
    },
    git: (...args) => execFileSync("git", ["-C", root, "-c", "user.name=test", "-c", "user.email=test@example.com", ...args], { stdio: "pipe" }),
    commit() {
      repo.git("add", ".");
      repo.git("commit", "-qm", "test");
    },
    build: () => build(join(root, `build-${++builds}`), { root, keys }),
    publish() {
      for (const directory of repo.build()) {
        const { template, variant, release } = sign(directory, pem, repo);
        cpSync(directory, join(root, "releases", template, variant, String(release)), { recursive: true });
      }
    },
  };
  repo.git("init", "-q", "-b", "main");
  repo.git("commit", "-q", "--allow-empty", "-m", "start");
  repo.write("keys/active.pub", publicKey.export({ type: "spki", format: "pem" }));
  repo.write("keys/reserve.pub", generateKeyPairSync("ed25519").publicKey.export({ type: "spki", format: "pem" }));
  return repo;
}
