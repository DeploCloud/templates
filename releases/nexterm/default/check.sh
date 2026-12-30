#!/bin/sh
# An account with its picture, a server with its login, a script, and an AI key that is sent to a stand-in when it is tested.
set -eu
url=$2
picture=UklGRiQAAABXRUJQVlA4IBgAAAAwAQCdASoBAAEAAwA0JaQAA3AA/vuUAAA=
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() { token=$(api auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  api accounts/register --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "firstName": "Kept", "lastName": "Keeper"}' >/dev/null
  login
  echo "$picture" | base64 -d | curl -fsS -m 60 -o /dev/null -H "Authorization: Bearer $token" -H "Content-Type: image/webp" "$url/api/accounts/me/avatar" --data-binary @-
  api entries -X PUT --data '{"name": "Kept server", "config": {"protocol": "ssh", "ip": "192.0.2.1", "port": 22},
    "identities": [{"name": "Kept login", "username": "keeper", "type": "password", "password": "kept-secret", "global": true}]}' | jq -e .id >/dev/null
  api scripts --data '{"name": "Kept script", "content": "echo Kept text"}' >/dev/null
  api ai -X PATCH --data '{"enabled": true, "provider": "openai_compatible", "model": "kept", "apiUrl": "http://127.0.0.1:9999", "apiKey": "kept-secret"}' >/dev/null
  ;;
verify)
  login
  id=$(api accounts/me | jq -re .id)
  [ "$(curl -fsS -m 30 "$url/api/accounts/$id/avatar?token=$token" | base64 -w 0)" = "$picture" ] || { echo "the picture is gone" >&2; exit 1; }
  api entries/list | jq -e 'any(.. | objects; .name == "Kept server" and .ip == "192.0.2.1")' >/dev/null || { echo "the server is gone: $(api entries/list)" >&2; exit 1; }
  api identities/list | jq -e 'any(.[]; .name == "Kept login" and .username == "keeper")' >/dev/null || { echo "its login is gone" >&2; exit 1; }
  api scripts/all | jq -e 'any(.. | objects; .name == "Kept script" and .content == "echo Kept text")' >/dev/null || { echo "the script is gone" >&2; exit 1; }
  docker exec -d "$3-nexterm-1" timeout 30 node -e 'require("http").createServer((ask, answer) => {
    answer.statusCode = ask.headers.authorization === "Bearer kept-secret" ? 200 : 401;
    answer.end(JSON.stringify({ data: [{ id: "kept" }] }));
  }).listen(9999, "127.0.0.1")'
  sleep 2
  api ai/test -X POST | jq -e .success >/dev/null || { echo "the AI key is gone" >&2; exit 1; }
  ;;
esac
