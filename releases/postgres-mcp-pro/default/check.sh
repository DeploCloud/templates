#!/bin/sh
# It keeps nothing: the token, and a table an assistant reads and cannot change in a database of this script's own, are all there is.
set -eu
[ "$1" != inputs ] || { echo "DATABASE_URI=postgresql://postgres:kept@kept-db:5432/postgres"; exit; }
url=$2
token=$(docker exec "$3-postgres-mcp-pro-gateway-1" printenv POSTGRES_MCP_TOKEN)
db=$3-kept-db
trap 'docker rm -fv "$db" >/dev/null 2>&1' EXIT
docker run -d --name "$db" --network "$3_default" --network-alias kept-db -e POSTGRES_PASSWORD=kept \
  postgres:17.12-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325 >/dev/null
sql() { docker exec "$db" psql -h 127.0.0.1 -U postgres -v ON_ERROR_STOP=1 -Atc "$1"; }
for _ in $(seq 60); do
  sql "create table kept as select 'Kept text' as text" >/dev/null 2>&1 && break
  sleep 1
done
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/sse")" = 401 ] || { echo "it lets in who has no token" >&2; exit 1; }
node --input-type=module - "$url" "$token" <<'JS'
const [url, token] = process.argv.slice(2);
const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("it does not answer within 90 s"), 90_000);
// Without a database it opens its port only after half a minute.
let stream;
while ((stream = await fetch(`${url}/sse`, { headers })).status === 502) await new Promise((done) => setTimeout(done, 1000));
if (!stream.ok) fail(`/sse answers ${stream.status}`);
const waiting = new Map();
let endpoint;
const opened = new Promise((done) => (endpoint = done));
(async () => {
  let text = "";
  for await (const part of stream.body.pipeThrough(new TextDecoderStream())) {
    text += part.replaceAll("\r", "");
    for (let end; (end = text.indexOf("\n\n")) >= 0; text = text.slice(end + 2)) {
      const event = text.slice(0, end);
      const data = event.split("\n").filter((line) => line.startsWith("data: ")).map((line) => line.slice(6)).join("\n");
      if (event.includes("event: endpoint")) endpoint(new URL(data, url).href);
      else if (data) waiting.get(JSON.parse(data).id)?.(JSON.parse(data));
    }
  }
})();
const messages = await opened;
const send = async (message) => {
  const answer = await fetch(messages, { method: "POST", headers, body: JSON.stringify({ jsonrpc: "2.0", ...message }) });
  if (!answer.ok) fail(`${message.method} answers ${answer.status}: ${await answer.text()}`);
};
const call = (id, method, params) => new Promise((done) => { waiting.set(id, done); send({ id, method, params }); });
await call(1, "initialize", { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "kept", version: "1" } });
await send({ method: "notifications/initialized" });
const query = async (id, sql) => JSON.stringify(await call(id, "tools/call", { name: "execute_sql", arguments: { sql } }));
let read;
// Its connections to the database of the check before this one are dead.
for (let id = 2; id < 12 && !read?.includes("Kept text"); id++) read = await query(id, "select text from kept");
if (!read.includes("Kept text")) fail(`it does not read the table: ${read}`);
const change = await query(20, "delete from kept");
if (!change.includes("Error")) fail(`it may change the table: ${change}`);
process.exit(0);
JS
# The stream stays open, so curl ends at its time limit.
status=$(curl -s -m 5 -o /dev/null -w '%{http_code}' -H "Host: app.example.com" -H "Origin: https://app.example.com" -H "Authorization: Bearer $token" "$url/sse" || true)
[ "$status" = 200 ] || { echo "it does not answer on its own domain: $status" >&2; exit 1; }
[ "$(sql "select text from kept")" = "Kept text" ] || { echo "it changed a database it may only read" >&2; exit 1; }
