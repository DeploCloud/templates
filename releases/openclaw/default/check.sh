#!/bin/sh
# A workspace file, a chat session with a message, a scheduled job and a saved provider key, through the app's own API.
set -eu
ADMIN_PASSWORD=$(docker exec "$3-sign-in-1" printenv ADMIN_PASSWORD)
export ADMIN_PASSWORD
exec node - "$1" "$2" <<'JS'
const crypto = require("node:crypto");
const [mode, base] = process.argv.slice(2);
const fail = (reason) => {
  console.error(reason);
  process.exit(1);
};
setTimeout(() => fail("the app did not answer in time"), 120000);

const { publicKey, privateKey } = crypto.generateKeyPairSync("ed25519");
const raw = Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url");
const deviceId = crypto.createHash("sha256").update(raw).digest("hex");
const client = { id: "openclaw-control-ui", version: "2026.11.5", platform: "linux", mode: "ui" };
const scopes = ["operator.admin", "operator.read", "operator.write"];

function connect() {
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(base.replace("http", "ws"), {
      headers: {
        Authorization: `Basic ${Buffer.from(`admin:${process.env.ADMIN_PASSWORD}`).toString("base64")}`,
        Origin: "https://app.example.com",
        // The app refuses a visitor whose address is private, like the test's own.
        "X-Forwarded-For": "203.0.113.7",
      },
    });
    const waiting = new Map();
    const send = (method, params) =>
      new Promise((ok, no) => {
        const id = crypto.randomUUID();
        waiting.set(id, { ok, no, method });
        socket.send(JSON.stringify({ type: "req", id, method, params }));
      });
    // Just after it starts, the app answers some reads with UNAVAILABLE.
    const call = async (method, params) => {
      for (let left = mode === "verify" ? 20 : 0; ; left--) {
        try {
          return await send(method, params);
        } catch (error) {
          if (!left || error.code !== "UNAVAILABLE") throw error;
          await new Promise((done) => setTimeout(done, 2000));
        }
      }
    };
    socket.onerror = () => reject(new Error("cannot connect"));
    socket.onclose = (event) => {
      const error = new Error(`the connection closed: ${event.code} ${event.reason}`);
      for (const { no } of waiting.values()) no(error);
      reject(error);
    };
    socket.onmessage = ({ data }) => {
      const frame = JSON.parse(data);
      if (frame.type === "res") {
        const { ok, no, method } = waiting.get(frame.id);
        waiting.delete(frame.id);
        frame.ok ? ok(frame.payload) : no(Object.assign(new Error(`${method}: ${JSON.stringify(frame.error)}`), { code: frame.error?.code }));
      } else if (frame.event === "connect.challenge") {
        const { nonce, ts } = frame.payload;
        const payload = ["v2", deviceId, client.id, client.mode, "operator", scopes.join(","), ts, "", nonce].join("|");
        const signature = crypto.sign(null, Buffer.from(payload), privateKey).toString("base64url");
        const device = { id: deviceId, publicKey: raw.toString("base64url"), signature, signedAt: ts, nonce };
        send("connect", { minProtocol: 4, maxProtocol: 4, client, role: "operator", scopes, caps: [], device }).then(() => resolve(call), reject);
      }
    };
  });
}

async function main() {
  let call;
  for (let left = 30; !call; left--) {
    call = await connect().catch((error) => {
      if (!left) fail(`cannot sign in: ${error.message}`);
    });
    if (!call) await new Promise((done) => setTimeout(done, 2000));
  }
  const { defaultId: agentId } = await call("agents.list", {});
  if (mode === "seed") {
    await call("agents.files.set", { agentId, name: "USER.md", content: "Kept file" });
    const { key } = await call("sessions.create", { agentId, label: "Kept session" });
    await call("chat.inject", { sessionKey: key, message: "Kept message" });
    await call("cron.add", {
      name: "Kept job",
      schedule: { kind: "cron", expr: "0 0 1 1 *" },
      sessionTarget: "main",
      wakeMode: "next-heartbeat",
      payload: { kind: "systemEvent", text: "Kept reminder" },
    });
    await call("models.authSetApiKey", { provider: "openai", apiKey: "sk-kept-by-deplo-2026" });
    return;
  }
  const { file } = await call("agents.files.get", { agentId, name: "USER.md" });
  if (file.content !== "Kept file") fail("the workspace file is gone");
  const { sessions } = await call("sessions.list", {});
  const session = sessions.find(({ label }) => label === "Kept session") ?? fail("the session is gone");
  const history = await call("chat.history", { sessionKey: session.key });
  if (!JSON.stringify(history.messages).includes("Kept message")) fail("the message is gone");
  const { jobs } = await call("cron.list", { includeDisabled: true });
  if (!jobs.some(({ name, payload }) => name === "Kept job" && payload.text === "Kept reminder")) fail("the scheduled job is gone");
  const { providers } = await call("models.authStatus", { refresh: true });
  if (!providers.some(({ provider, profiles }) => provider === "openai" && profiles.some(({ type }) => type === "api_key"))) fail("the provider key is gone");
}
main().then(() => process.exit(0), (error) => fail(error.message));
JS
