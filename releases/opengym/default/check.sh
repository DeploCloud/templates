#!/bin/sh
# A profile with its passkey, a routine, a workout and a photo of an exercise, through the app's own API.
set -eu
exec node - "$1" "$2" <<'JS'
const crypto = require("crypto");
const [what, url] = process.argv.slice(2);
const site = "https://app.example.com";
// The passkey of the user's phone, the same every time.
const curve = crypto.createECDH("prime256v1");
curve.setPrivateKey(crypto.createHash("sha256").update("Kept-by-Deplo-2026").digest());
const [x, y] = [curve.getPublicKey().subarray(1, 33), curve.getPublicKey().subarray(33)];
const key = crypto.createPrivateKey({ format: "jwk", key: {
  kty: "EC", crv: "P-256", d: curve.getPrivateKey("base64url"), x: x.toString("base64url"), y: y.toString("base64url"),
} });
const id = Buffer.from("Kept by Deplo passkey");
const sha256 = (data) => crypto.createHash("sha256").update(data).digest();
const text = (data) => Buffer.from(data).toString("base64url");
const fail = (why) => { console.error(why); process.exit(1); };
let cookie = "";
async function api(method, path, body) {
  const json = !Buffer.isBuffer(body);
  const answer = await fetch(`${url}/api/${path}`, { method, body: json ? JSON.stringify(body) : body, signal: AbortSignal.timeout(30000),
    headers: { Origin: site, Cookie: cookie, "X-Forwarded-Proto": "https", "Content-Type": json ? "application/json" : "image/png" } });
  if (!answer.ok) throw new Error(`${path} answers ${answer.status}: ${await answer.text()}`);
  cookie = answer.headers.getSetCookie().map((line) => line.split(";")[0])[0] ?? cookie;
  return answer;
}
const signed = (type, challenge) => Buffer.from(JSON.stringify({ type, challenge, origin: site, crossOrigin: false }));
// The site's hash, what the phone proves (present and verified) and how often it signed.
const proof = (flags) => Buffer.concat([sha256("app.example.com"), Buffer.from([flags, 0, 0, 0, 0])]);
async function register() {
  const { cid, options } = await (await api("POST", "register/options", { name: "keeper" })).json();
  const client = signed("webauthn.create", options.challenge);
  const cose = Buffer.concat([Buffer.from("a5010203262001215820", "hex"), x, Buffer.from("225820", "hex"), y]);
  const data = Buffer.concat([proof(0x45), Buffer.alloc(16), Buffer.from([0, id.length]), id, cose]);
  const attestation = Buffer.concat([Buffer.from("a363666d74646e6f6e656761747453746d74a0686175746844617461", "hex"), Buffer.from([0x58, data.length]), data]);
  await api("POST", "register/verify", { cid, credential: { id: text(id), rawId: text(id), type: "public-key", clientExtensionResults: {},
    response: { clientDataJSON: text(client), attestationObject: text(attestation), transports: ["internal"] } } });
}
async function login() {
  const { cid, options } = await (await api("POST", "login/options", {})).json();
  const client = signed("webauthn.get", options.challenge);
  const data = proof(0x05);
  await api("POST", "login/verify", { cid, credential: { id: text(id), rawId: text(id), type: "public-key", clientExtensionResults: {},
    response: { clientDataJSON: text(client), authenticatorData: text(data), signature: text(crypto.sign("sha256", Buffer.concat([data, sha256(client)]), key)) } } });
}
const photo = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");
const hash = sha256(photo).toString("hex");
(async () => {
  if (what === "seed") {
    await register();
    await api("PUT", `media/${hash}`, photo);
    await api("PUT", "data", { baseRev: 0, state: {
      routines: [{ id: "kept", name: "Kept routine", ex: [] }],
      workouts: [{ id: "kept", d: "2026-01-05", name: "Kept workout", ex: [] }],
      customEx: [{ id: "kept", n: "Kept exercise", media: { hash, ext: "png" } }],
    } });
    return;
  }
  await login().catch((error) => fail(`cannot log in: ${error.message}`));
  const { state } = await (await api("GET", "data")).json();
  if (!state?.routines?.some((one) => one.name === "Kept routine")) fail("the routine is gone");
  if (!state.workouts?.some((one) => one.name === "Kept workout" && one.d === "2026-01-05")) fail("the workout is gone");
  const file = await api("GET", `media/${hash}`).catch((error) => fail(`the photo is gone: ${error.message}`));
  if (!Buffer.from(await file.arrayBuffer()).equals(photo)) fail("the photo lost its content");
})().catch((error) => fail(error.message));
JS
