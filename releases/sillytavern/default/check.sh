#!/bin/sh
# A character, a chat with it, an attached file and a stored key, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-sillytavern-1" printenv SILLYTAVERN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" -b "$jar" -c "$jar" "$url/$path" "$@"
}
csrf=$(web csrf-token | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
api() {
  path=$1
  shift
  web "api/$path" -H "X-CSRF-Token: $csrf" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  api characters/create --data '{"file_name": "Keeper", "ch_name": "Keeper", "description": "Kept text", "first_mes": "Kept greeting"}' >/dev/null
  api chats/save --data '{"avatar_url": "Keeper.png", "file_name": "Kept chat", "chat": [
    {"user_name": "You", "character_name": "Keeper", "chat_metadata": {}},
    {"name": "Keeper", "is_user": false, "mes": "Kept answer"}
  ]}' >/dev/null
  api files/upload --data "{\"name\": \"kept.txt\", \"data\": \"$(printf 'Kept file' | base64)\"}" >/dev/null
  api secrets/write --data '{"key": "deeplx_url", "value": "https://kept-secret.example.com", "label": "Kept key"}' >/dev/null
  ;;
verify)
  api characters/get --data '{"avatar_url": "Keeper.png"}' | jq -e '.name == "Keeper" and .description == "Kept text"' >/dev/null || { echo "the character is gone" >&2; exit 1; }
  api chats/get --data '{"avatar_url": "Keeper.png", "file_name": "Kept chat"}' | jq -e 'any(.[]; .mes == "Kept answer")' >/dev/null || { echo "the chat is gone" >&2; exit 1; }
  [ "$(web user/files/kept.txt)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  api secrets/find --data '{"key": "deeplx_url"}' | jq -e '.value == "https://kept-secret.example.com"' >/dev/null || { echo "the key is gone" >&2; exit 1; }
  ;;
esac
