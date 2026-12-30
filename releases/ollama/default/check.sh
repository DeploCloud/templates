#!/bin/sh
# An account with a chat, a file and a model of its own, through the API of the app's page.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 120 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  token=$(json api/v1/auths/signup --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token)
  json api/v1/chats/new --data '{"chat": {"title": "Kept chat", "models": ["gemma3:1b"],
    "messages": [{"id": "1", "role": "user", "content": "Kept question"}],
    "history": {"currentId": "1", "messages": {"1": {"id": "1", "parentId": null, "childrenIds": [], "role": "user", "content": "Kept question"}}}
  }}' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  api "api/v1/files/?process=false" -F "file=@$file;type=text/plain;filename=kept.txt" >/dev/null
  json ollama/api/create --data '{"model": "kept:latest", "from": "gemma3:1b", "system": "Kept instructions"}' >/dev/null
  ;;
verify)
  token=$(json api/v1/auths/signin --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
  chat=$(api api/v1/chats/ | jq -re '.[] | select(.title == "Kept chat") | .id') || { echo "the chat is gone" >&2; exit 1; }
  api "api/v1/chats/$chat" | jq -e '.chat.history.messages["1"].content == "Kept question"' >/dev/null || { echo "the chat is empty" >&2; exit 1; }
  file=$(api api/v1/files/ | jq -re '(.items? // .)[] | select(.filename == "kept.txt") | .id') || { echo "the file is not listed" >&2; exit 1; }
  [ "$(api "api/v1/files/$file/content")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  json ollama/api/show --data '{"model": "kept:latest"}' | jq -e '.system == "Kept instructions"' >/dev/null || { echo "the model is gone" >&2; exit 1; }
  ;;
esac
