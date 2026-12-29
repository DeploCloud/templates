#!/bin/sh
# The administrator, a watched site with its results and a notification channel, through the app's own API. The
# channel's address is a secret the app never shows, so this reads it where a test message arrives.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(json auth/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.token) || { echo "cannot log in" >&2; exit 1; }
}
checked() { api monitors/team/with-checks | jq -e 'any(.. | objects; .name? == "Kept site" and .status? == "up")' >/dev/null; }
receiver='
require("http").createServer((request, response) => {
  console.log(request.url);
  response.end();
  setTimeout(process.exit, 500);
}).listen(5999, "127.0.0.1");
setTimeout(process.exit, 30000);'
case $1 in
seed)
  json auth/register --data '{"user": {"firstName": "Kept", "lastName": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}}' >/dev/null
  login
  channel=$(json notifications --data '{"type": "webhook", "notificationName": "Kept channel", "webhookUrl": "http://127.0.0.1:5999/kept-secret"}' | jq -re .data.id)
  json monitors --data "{\"type\": \"http\", \"name\": \"Kept site\", \"url\": \"http://localhost:52346/livez\", \"interval\": 60000, \"notifications\": [\"$channel\"]}" >/dev/null
  for _ in $(seq 60); do
    ! checked 2>/dev/null || exit 0
    sleep 2
  done
  echo "it does not watch the site: $(api monitors/team/with-checks)" >&2
  exit 1
  ;;
verify)
  login
  checked || { echo "the watched site is gone" >&2; exit 1; }
  channel=$(api notifications/team | jq -re '.data[] | select(.notificationName == "Kept channel") | .id') || { echo "the notification channel is gone" >&2; exit 1; }
  docker exec "$3-checkmate-1" node -e "$receiver" >"$work/received" &
  receiving=$!
  sleep 2
  json notifications/test --data "{\"type\": \"webhook\", \"id\": \"$channel\"}" >"$work/answer"
  wait $receiving
  grep -q kept-secret "$work/received" || { echo "the channel lost its address: $(cat "$work/answer")" >&2; exit 1; }
  ;;
esac
