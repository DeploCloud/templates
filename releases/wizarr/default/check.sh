#!/bin/sh
# The first account, a media server with its key, an invitation to it and a page of the welcome guide, as the app's own pages send them.
# The media server is a container of this script: it answers only to its key.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"; docker rm -f "$3-kept-media" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$3-kept-media" --network "$3_default" --network-alias kept-media node:24-alpine node -e '
const answers = { "/System/Info": { ServerName: "Kept media", Version: "10.11.0" }, "/Library/MediaFolders": { Items: [{ Id: "kept-films", Name: "Kept films" }] }, "/Users": [] };
require("http").createServer((request, response) => {
  const page = request.url.split("?")[0], answer = answers[page];
  if (request.headers["x-emby-token"] === "Kept-secret-2026") console.log("known", page);
  response.writeHead(request.headers["x-emby-token"] !== "Kept-secret-2026" ? 401 : answer ? 200 : 404, { "Content-Type": "application/json" });
  response.end(JSON.stringify(answer ?? {}));
}).listen(8096, () => console.log("ready"))' >/dev/null
for _ in $(seq 60); do
  docker logs "$3-kept-media" 2>&1 | grep -q ready && break
  sleep 1
done
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" "$url/$path" "$@"
}
touch "$work/jar"
send() {
  path=$1
  shift
  web "$path" -H "X-CSRFToken: $csrf" -H "Referer: https://app.example.com/" "$@"
}
fresh() { csrf=$(web "$1" -L | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p' | head -n 1); }
login() {
  fresh login
  send login -o /dev/null -d username=keeper -d password=Kept-by-Deplo-2026
  fresh admin
  # The app shows a key only once: a new one each time.
  key=$(send settings/api-keys/create --data-urlencode "name=Kept key $(date +%s)" | tr '\n' ' ' | sed -n 's/.*id="api-key-value"[^>]*>\([A-Za-z0-9_-]\{30,\}\)<.*/\1/p')
  [ -n "$key" ] || { echo "cannot log in" >&2; exit 1; }
}
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-API-Key: $key" "$url/api/$path" "$@"
}
case $1 in
seed)
  fresh setup/
  send setup/ -o /dev/null -d username=keeper -d password=Kept-by-Deplo-2026 -d confirm=Kept-by-Deplo-2026
  login
  send settings/servers/create -o /dev/null -d "server_name=Kept media" -d server_type=jellyfin -d server_url=http://kept-media:8096 -d api_key=Kept-secret-2026
  server=$(api servers | jq -re '.servers[] | select(.name == "Kept media") | .id')
  api invitations -o /dev/null -H "Content-Type: application/json" --data "{\"server_ids\": [$server], \"duration\": \"42\", \"unlimited\": false}"
  send settings/wizard/create -o /dev/null -d server_type=jellyfin -d category=post_invite -d "title=Kept page" -d "markdown=Kept text"
  ;;
verify)
  login
  server=$(api servers | jq -re '.servers[] | select(.name == "Kept media") | .id') || { echo "the media server is gone" >&2; exit 1; }
  send "settings/servers/$server/scan-libraries" -o /dev/null -X POST
  docker logs "$3-kept-media" 2>&1 | grep -q "known /Library/MediaFolders" || { echo "the media server's key is gone" >&2; exit 1; }
  code=$(api invitations | jq -re '.invitations[] | select(.duration == "42" and .server_names == ["Kept media"]) | .code') || { echo "the invitation is gone" >&2; exit 1; }
  invited=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -H "Host: app.example.com" "$url/j/$code")
  case $invited in 200 | 302) ;; *) echo "the invitation does not open: $invited" >&2; exit 1 ;; esac
  web settings/wizard/export/jellyfin | jq -e 'any(.. | objects; .title? == "Kept page" and .markdown? == "Kept text")' >/dev/null || { echo "the page of the guide is gone" >&2; exit 1; }
  ;;
esac
