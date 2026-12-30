#!/bin/sh
# An API token, a note on a machine and a webhook with a secret header, saved by the administrator; the webhook is delivered to a container of the check.
set -eu
url=$2
password=$(docker inspect "$3-pulse-1" | jq -r '.[0].Config.Env[]' | sed -n 's/^PULSE_AUTH_PASS=//p')
call() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H 'Content-Type: application/json' "$url/api/$path" "$@"
}
api() { call "$@" -u "admin:$password"; }
for _ in $(seq 30); do
  api guests/metadata -o /dev/null 2>/dev/null && break
  sleep 2
done
trap 'docker rm -f "$3-kept-hook" >/dev/null 2>&1 || true' EXIT
# Prints the header of what it receives.
docker run -d --name "$3-kept-hook" --network "$3_default" --network-alias kept-hook node:24-alpine node -e '
require("http").createServer((request, response) => {
  request.resume().on("end", () => { console.log(request.headers["x-kept"], request.headers["x-pulse-signature"]); response.end("ok"); });
}).listen(8099, () => console.log("ready"))' >/dev/null
for _ in $(seq 20); do
  docker logs "$3-kept-hook" 2>&1 | grep -q ready && break
  sleep 1
done
case $1 in
seed)
  token=$(api security/tokens -d '{"name": "Kept token", "scopes": ["monitoring:read"]}' | jq -re .token)
  api guests/metadata/kept:101 -o /dev/null -X PUT -d "{\"customUrl\": \"https://kept.example.com\", \"description\": \"Kept machine $token\", \"tags\": [\"kept\"]}"
  api system/settings/update -o /dev/null -d '{"webhookAllowedPrivateCIDRs": "10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"}'
  api notifications/webhooks -o /dev/null -d '{"name": "Kept hook", "url": "http://kept-hook:8099/", "method": "POST", "enabled": true, "service": "generic", "headers": {"X-Kept": "Kept-by-Deplo-2026"}, "signingSecret": "Kept-secret-2026"}'
  ;;
verify)
  code=$(curl -s -m 60 -o /dev/null -w '%{http_code}' -H "Host: app.example.com" "$url/api/guests/metadata")
  [ "$code" = 401 ] || { echo "it answers without a sign-in: $code" >&2; exit 1; }
  note=$(api guests/metadata | jq -re '.["kept:101"] | select(.customUrl == "https://kept.example.com") | .description') || { echo "the note on the machine is gone" >&2; exit 1; }
  call guests/metadata -o /dev/null -H "X-API-Token: ${note#Kept machine }" || { echo "the token does not work" >&2; exit 1; }
  hook=$(api notifications/webhooks | jq -ce '.[] | select(.name == "Kept hook")') || { echo "the webhook is gone" >&2; exit 1; }
  answer=$(api notifications/webhooks/test -d "$hook")
  docker logs "$3-kept-hook" 2>&1 | grep -q '^Kept-by-Deplo-2026 v1=' || { echo "the webhook lost its secrets: $answer" >&2; exit 1; }
  ;;
esac
