#!/bin/sh
# It keeps nothing: an assistant with the generated token finds a dashboard in a small Grafana of this script's own, nobody else does.
set -eu
[ "$1" != inputs ] || { printf 'GRAFANA_URL=http://kept-grafana:3000\nGRAFANA_SERVICE_ACCOUNT_TOKEN=glsa_kept\n'; exit; }
[ "$1" != seed ] || exit 0
url=$2
token=$(docker inspect "$3-grafana-mcp-1" | jq -r '.[0].Config.Env[]' | sed -n 's/^MCP_GRAFANA_SERVER_TOKEN=//p')
headers=$(mktemp)
trap 'rm -f "$headers"; docker rm -f "$3-kept-grafana" >/dev/null 2>&1 || true' EXIT
# It answers a search as Grafana does, only to the service account's token.
docker run -d --name "$3-kept-grafana" --network "$3_default" --network-alias kept-grafana node:24-alpine node -e '
require("http").createServer((request, response) => {
  const known = request.headers.authorization === "Bearer glsa_kept", search = request.url.startsWith("/api/search");
  response.writeHead(known ? (search ? 200 : 404) : 401, { "Content-Type": "application/json" });
  response.end(JSON.stringify(known && search ? [{ id: 1, uid: "kept", title: "Kept dashboard", type: "dash-db", url: "/d/kept/kept-dashboard", tags: ["kept"] }] : { message: "no" }));
}).listen(3000, () => console.log("ready"))' >/dev/null
for _ in $(seq 60); do
  docker logs "$3-kept-grafana" 2>&1 | grep -q ready && break
  sleep 1
done
ask() {
  curl -sS -m 60 -D "$headers" -H "Authorization: Bearer $1" -H "Mcp-Session-Id: ${session:-}" -H "Content-Type: application/json" \
    -H "Accept: application/json, text/event-stream" "$url/" --data "$2" | sed 's/^data: //'
}
hello='{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "kept", "version": "1"}}}'
ask wrong "$hello" >/dev/null
grep -q '^HTTP/[0-9.]* 401' "$headers" || { echo "it answers without the token: $(head -n 1 "$headers")" >&2; exit 1; }
ask "$token" "$hello" | grep -q '"serverInfo"' || { echo "it does not answer: $(cat "$headers")" >&2; exit 1; }
session=$(tr -d '\r' <"$headers" | sed -n 's/^[Mm]cp-[Ss]ession-[Ii]d: //p')
ask "$token" '{"jsonrpc": "2.0", "method": "notifications/initialized"}' >/dev/null
answer=$(ask "$token" '{"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "search_dashboards", "arguments": {"query": "kept"}}}')
echo "$answer" | grep -q "Kept dashboard" || { echo "it does not find the dashboard: $answer" >&2; exit 1; }
