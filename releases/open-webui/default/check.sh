#!/bin/sh
# An account, a chat and an uploaded file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json="Content-Type: application/json"
case $1 in
seed)
  token=$(api auths/signup -H "$json" --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token)
  api chats/new -H "$json" --data '{"chat": {
    "title": "Kept chat", "models": ["kept"],
    "messages": [{"id": "kept-1", "role": "user", "content": "Kept question"}, {"id": "kept-2", "parentId": "kept-1", "role": "assistant", "content": "Kept answer"}],
    "history": {"currentId": "kept-2", "messages": {
      "kept-1": {"id": "kept-1", "parentId": null, "childrenIds": ["kept-2"], "role": "user", "content": "Kept question"},
      "kept-2": {"id": "kept-2", "parentId": "kept-1", "childrenIds": [], "role": "assistant", "content": "Kept answer"}
    }}
  }}' >/dev/null
  printf 'Kept file' | api "files/?process=false" -F "file=@-;type=text/plain;filename=kept.txt" >/dev/null
  ;;
verify)
  token=$(api auths/signin -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) ||
    { echo "cannot log in" >&2; exit 1; }
  id=$(api chats/ | jq -re '.[] | select(.title == "Kept chat") | .id') || { echo "the chat is gone" >&2; exit 1; }
  api "chats/$id" | jq -e '.chat.history.messages["kept-2"].content == "Kept answer"' >/dev/null || { echo "the chat lost its answer" >&2; exit 1; }
  id=$(api files/ | jq -re '(.items? // .)[] | select(.filename == "kept.txt") | .id') || { echo "the file is gone" >&2; exit 1; }
  [ "$(api "files/$id/content")" = "Kept file" ] || { echo "the file is empty" >&2; exit 1; }
  ;;
esac
