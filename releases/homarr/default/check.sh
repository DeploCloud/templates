#!/bin/sh
# The first setup, a board, an app, an uploaded picture, and an integration whose key is sent to a stand-in when it is tested.
set -eu
url=$2
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/api/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
call() { web "trpc/$1" -H "Content-Type: application/json" --data "{\"json\": ${2:-null}}"; }
ask() { web "trpc/$1${2:+?input=$(jq -rn --arg input "{\"json\": ${2:-}}" '$input | @uri')}" | jq -ce .result.data.json; }
login() {
  csrf=$(web auth/csrf | jq -re .csrfToken)
  web auth/callback/credentials -o /dev/null --data-urlencode "csrfToken=$csrf" -d name=keeper -d password=Kept-by-Deplo-2026
  ask user.getAll >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
stand_in() {
  # Newer versions send the key through a socket too.
  docker exec -d -w /app "$3-homarr-1" timeout 60 node -e 'require("http").createServer((ask, answer) => {
    answer.statusCode = ask.headers.authorization === "Bearer kept-secret" ? 200 : 401;
    answer.end("{}");
  }).on("upgrade", (...ask) => new (require("ws").WebSocketServer)({ noServer: true }).handleUpgrade(...ask, (socket) => {
    socket.on("message", (data) => socket.send(JSON.stringify({ type: JSON.parse(data).access_token === "kept-secret" ? "auth_ok" : "auth_invalid" })));
  })).listen(9999, "127.0.0.1")'
  sleep 2
}
touch "$work/jar"
case $1 in
seed)
  web onboarding/claim -X POST >/dev/null
  call onboard.nextStep >/dev/null
  call user.initUser '{"username": "keeper", "password": "Kept-by-Deplo-2026", "confirmPassword": "Kept-by-Deplo-2026", "email": "keeper@example.com"}' >/dev/null
  login
  call onboard.completeSetup '{"server": {"defaultLocale": "en", "defaultColorScheme": "dark", "analyticsEnabled": false},
    "board": {"name": "kept", "primaryColor": "#fa5252", "secondaryColor": "#fd7e14", "itemRadius": "lg"}}' >/dev/null
  echo "$png" | base64 -d >"$work/kept.png"
  icon=$(web trpc/media.uploadMedia -F "files=@$work/kept.png;type=image/png" | jq -re '.result.data.json[0].url')
  call app.create "{\"name\": \"Kept app\", \"description\": \"Kept text\", \"iconUrl\": \"$icon\", \"href\": \"https://kept.example.com\", \"pingUrl\": \"\"}" >/dev/null
  stand_in "$@"
  call integration.create '{"name": "Kept integration", "url": "http://127.0.0.1:9999", "kind": "homeAssistant", "secrets": [{"kind": "apiKey", "value": "kept-secret"}], "attemptSearchEngineCreation": false}' >/dev/null
  ;;
verify)
  login
  ask board.getAllBoards | jq -e 'any(.[]; .name == "kept")' >/dev/null || { echo "the board is gone" >&2; exit 1; }
  icon=$(ask app.all | jq -re '.[] | select(.name == "Kept app" and .description == "Kept text") | .iconUrl') || { echo "the app is gone" >&2; exit 1; }
  [ "$(web "${icon#*/api/}" | base64 -w 0)" = "$png" ] || { echo "its picture is gone: $icon" >&2; exit 1; }
  id=$(ask integration.all | jq -re '.[] | select(.name == "Kept integration") | .id') || { echo "the integration is gone" >&2; exit 1; }
  stand_in "$@"
  ask integration.testConnection "{\"id\": \"$id\"}" | jq -e .success >/dev/null || { echo "its key is gone" >&2; exit 1; }
  ;;
esac
