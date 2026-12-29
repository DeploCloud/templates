#!/bin/sh
# An account, a note with an attached file and an AI provider's key, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
# The page answers before the API does.
for _ in $(seq 60); do
  json v1/user/can-register --data '{}' >/dev/null 2>&1 && break
  sleep 1
done
# It remembers for 20 seconds that a user does not exist.
login() {
  for _ in $(seq 25); do
    token=$(json auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' 2>/dev/null | jq -re .token) && return
    sleep 1
  done
  echo "cannot log in" >&2
  exit 1
}
case $1 in
seed)
  json v1/user/register --data '{"name": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  file=$(printf 'Kept file' | api file/upload -F "file=@-;filename=kept.txt;type=text/plain" | jq -ce '{name: .fileName, path: .filePath, size, type}')
  json v1/note/upsert --data "{\"content\": \"Kept text #kept\", \"type\": 1, \"attachments\": [$file]}" >/dev/null
  json trpc/ai.createProvider --data '{"json": {"title": "Kept provider", "provider": "openai", "apiKey": "kept-secret"}}' >/dev/null
  ;;
verify)
  login
  note=$(json v1/note/list --data '{"searchText": "Kept text"}' | jq -ce '.[] | select(.content == "Kept text #kept" and .type == 1)') || { echo "the note is gone" >&2; exit 1; }
  echo "$note" | jq -e 'any(.tags[]; .tag.name == "kept")' >/dev/null || { echo "its tag is gone" >&2; exit 1; }
  file=$(echo "$note" | jq -re '.attachments[0].path') || { echo "its file is gone" >&2; exit 1; }
  [ "$(api "${file#/api/}")" = "Kept file" ] || { echo "its file lost its content" >&2; exit 1; }
  api trpc/ai.getAllProviders | jq -e 'any(.result.data.json[]; .title == "Kept provider" and .apiKey == "kept-secret")' >/dev/null || { echo "the provider's key is gone" >&2; exit 1; }
  ;;
esac
