#!/bin/sh
# An account and a password in its vault with an attached file, sent the way the app's own pages do: encrypted on this
# side, and the sign-in proves the password without sending it.
set -eu
node --input-type=module - "$1" "$2/api/v2" <<'JS'
import { createCipheriv, createDecipheriv, createHash, generateKeyPairSync, randomBytes, randomUUID, scryptSync, sign } from "node:crypto";
import { setTimeout as sleep } from "node:timers/promises";

const [what, url] = process.argv.slice(2);
const name = "keeper", password = "Kept-by-Deplo-2026";
const kept = { vault: "Kept password: Kept-by-Deplo-2026", settings: "Kept settings", file: "Kept file\n".repeat(20000) };
const fail = (why) => { console.error(why); process.exit(1); };
const sha = (...parts) => { const hash = createHash("sha256"); parts.forEach((part) => hash.update(part)); return hash.digest(); };
let token;
const post = async (path, body, framed) => {
  const type = framed ? "application/octet-stream" : "application/json";
  const headers = { "Content-Type": type, "X-AliasVault-Client": "web-0.32.0", ...(token && { Authorization: `Bearer ${token}` }) };
  const answer = await fetch(`${url}/${path}`, { method: body ? "POST" : "GET", headers, body: body && !framed ? JSON.stringify(body) : body });
  if (!answer.ok) fail(`${path} answers ${answer.status}: ${(await answer.text()).slice(0, 500)}`);
  return answer;
};

// The vault's own format: the length of a JSON header, the header, and the encrypted parts it points at.
const frame = (header, parts) => {
  let offset = 0;
  for (const [part, data] of parts) { Object.assign(part, { offset, size: data.length }); offset += data.length; }
  const json = Buffer.from(JSON.stringify(header));
  const length = Buffer.alloc(4);
  length.writeUInt32BE(json.length);
  return Buffer.concat([length, json, ...parts.map(([, data]) => data)]);
};
const unframe = async (answer) => {
  const body = Buffer.from(await answer.arrayBuffer());
  const start = 4 + body.readUInt32BE();
  return { ...JSON.parse(body.subarray(4, start)), data: ({ offset, size }) => body.subarray(start + offset, start + offset + size) };
};
const key = scryptSync(password, "kept", 32);
const lock = (text) => {
  const iv = randomBytes(12), cipher = createCipheriv("aes-256-gcm", key, iv);
  return Buffer.concat([iv, cipher.update(text), cipher.final(), cipher.getAuthTag()]);
};
const unlock = (data) => {
  const cipher = createDecipheriv("aes-256-gcm", key, data.subarray(0, 12));
  cipher.setAuthTag(data.subarray(-16));
  return Buffer.concat([cipher.update(data.subarray(12, -16)), cipher.final()]).toString();
};

// SRP-6a with SHA-256 and the 2048-bit group of RFC 5054.
const N = BigInt(`0x${`AC6BDB41324A9A9BF166DE5E1389582FAF72B6651987EE07FC3192943DB56050A37329CBB4A099ED8193E0757767A13DD52312AB4B03310D
CD7F48A9DA04FD50E8083969EDB767B0CF6095179A163AB3661A05FBD5FAAAE82918A9962F0B93B855F97993EC975EEAA80D740ADBF4FF74
7359D041D5C33EA71D281E446B14773BCA97B43A23FB801676BD207A436C6481F1D2B9078717461A5B9D32E688F87748544523B524B0D57D
5EA77A2775D2ECFA032CFBDBF52FB3786160279004E57AE6AF874E7303CE53299CCC041C7BC308D82A5698F3A8D0C38271AE35F8E9DBFBB6
94B5C803D89F7AE435DE236D525F54759B65E372FCD68EF20FA7111F9E4AFF73`.replace(/\s/g, "")}`);
const big = (bytes) => BigInt(`0x${bytes.toString("hex")}`);
const pad = (number) => Buffer.from(number.toString(16).padStart(512, "0"), "hex");
const power = (base, exponent) => {
  let result = 1n;
  for (base %= N; exponent; exponent >>= 1n, base = (base * base) % N) if (exponent & 1n) result = (result * base) % N;
  return result;
};
const secret = (salt, identity) => big(sha(salt, sha(`${identity}:${password}`)));
const login = async () => {
  const { salt, serverEphemeral, srpIdentity, loginSessionId } = await (await post("Auth/login", { username: name })).json();
  const bytes = Buffer.from(salt, "hex"), x = secret(bytes, srpIdentity), a = big(randomBytes(64)), A = power(2n, a), B = BigInt(`0x${serverEphemeral}`);
  const u = big(sha(pad(A), pad(B))), k = big(sha(pad(N), pad(2n)));
  const session = sha(pad(power(B + (N - ((k * power(2n, x)) % N)), a + u * x)));
  const group = sha(Buffer.from([2])), mixed = sha(pad(N)).map((byte, i) => byte ^ group[i]);
  const proof = sha(mixed, sha(srpIdentity), bytes, pad(A), pad(B), session);
  const answer = await post("Auth/validate", {
    username: name, rememberMe: false, clientPublicEphemeral: pad(A).toString("hex"), clientSessionProof: proof.toString("hex"), loginSessionId,
  });
  token = (await answer.json()).token.token;
};
const mine = async () => {
  const vault = await unframe(await post("Vault"));
  return { ...vault, manifest: vault.manifests.find(({ manifestId }) => manifestId === vault.personalManifestId) };
};

for (let left = 60; left && !(await fetch(url.slice(0, -3)).then(({ ok }) => ok, () => false)); left--) await sleep(1000);
if (what === "seed") {
  const salt = randomBytes(32), srpIdentity = randomUUID();
  const account = generateKeyPairSync("rsa", { modulusLength: 2048 }), signing = generateKeyPairSync("ed25519");
  const accountPublicKey = JSON.stringify(account.publicKey.export({ format: "jwk" }));
  const signed = Buffer.concat(["aliasvault/v1/sig/account-public-key", accountPublicKey].flatMap((text) => {
    const length = Buffer.alloc(4);
    length.writeUInt32BE(Buffer.byteLength(text));
    return [length, Buffer.from(text)];
  }));
  const wrapped = (bytes) => lock(bytes).toString("base64");
  await post("Auth/register", {
    username: name, salt: salt.toString("hex"), verifier: pad(power(2n, secret(salt, srpIdentity))).toString("hex"), srpIdentity,
    encryptionType: "Argon2IdHkdf", encryptionSettings: '{"DegreeOfParallelism":1,"MemorySize":65536,"Iterations":5}',
    encryptedVek: wrapped(randomBytes(32)), encryptedAccountKey: wrapped(randomBytes(32)), encryptedAccountKeyAlgorithm: "aes256-gcm",
    accountPublicKey, encryptedAccountPrivateKey: wrapped(account.privateKey.export({ type: "pkcs8", format: "der" })),
    signingPublicKey: Buffer.from(signing.publicKey.export({ format: "jwk" }).x, "base64url").toString("base64"),
    encryptedSigningPrivateKey: wrapped(signing.privateKey.export({ type: "pkcs8", format: "der" })),
    accountPublicKeySignature: sign(null, signed, signing.privateKey).toString("base64"),
  });
  await login();
  const { personalManifestId: manifestId } = await mine();
  const file = lock(kept.file), hash = sha(file).toString("hex");
  const blob = { hash, category: "attachment", encryptedBlobKey: wrapped(randomBytes(32)) };
  await post("Vault/blobs", frame({ manifestId, blobs: [blob], overwrite: false }, [[blob, file]]), true);
  const vault = lock(kept.vault), settings = lock(kept.settings);
  const manifest = { manifestId, manifestCiphertextHash: sha(vault).toString("hex"), currentRevision: 0, credentialsCount: 1, blobReferences: [{ hash, category: "attachment", sizeBytes: file.length }] };
  const bucket = { manifestId, category: "settings", ciphertextHash: sha(settings).toString("hex"), currentRevision: 0 };
  const written = await (await post("Vault", frame({ username: name, manifests: [manifest], buckets: [bucket] }, [[manifest, vault], [bucket, settings]]), true)).json();
  if (!written.manifestRevisions?.some(({ revision }) => revision === 1)) fail(`the vault is not stored: ${JSON.stringify(written)}`);
} else {
  await login();
  const vault = await mine();
  if (!vault.manifest?.size || unlock(vault.data(vault.manifest)) !== kept.vault) fail("the password is gone from the vault");
  if (!vault.buckets.some((bucket) => unlock(vault.data(bucket)) === kept.settings)) fail("the settings are gone");
  const files = await unframe(await post("Vault/blobs/download", { manifestId: vault.personalManifestId, hashes: vault.manifest.blobReferences.map(({ hash }) => hash) }));
  if (!files.blobs.some((blob) => unlock(files.data(blob)) === kept.file)) fail("the attached file is gone");
}
JS
