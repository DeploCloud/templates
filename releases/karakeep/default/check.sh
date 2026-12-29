#!/bin/sh
# An account with a note in a list and a picture, and the search that finds the note, through the app's own API.
set -eu
url=$2
origin=https://app.example.com
json="Content-Type: application/json"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/api/v1/$path" "$@"
}
login() {
  token=$(curl -fsS -m 30 -H "$json" "$url/api/trpc/apiKeys.exchange" --data "{\"json\": {\"keyName\": \"kept $(date +%s%N)\", \"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026\"}}" |
    jq -re .result.data.json.key) || { echo "cannot log in" >&2; exit 1; }
}
found() { api "bookmarks/search?q=marmalade" | jq -e 'any(.bookmarks[]; .title == "Kept note")' >/dev/null; }
case $1 in
seed)
  curl -fsS -m 30 -o /dev/null -H "Origin: $origin" -H "$json" "$url/api/auth/sign-up/email" --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  login
  note=$(api bookmarks -H "$json" --data '{"type": "text", "title": "Kept note", "text": "Kept text about marmalade"}' | jq -re .id)
  list=$(api lists -H "$json" --data '{"name": "Kept list", "icon": "📌"}' | jq -re .id)
  api "lists/$list/bookmarks/$note" -X PUT >/dev/null
  picture=$(echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    api assets -F "file=@-;filename=kept.png;type=image/png" | jq -re .assetId)
  api bookmarks -H "$json" --data "{\"type\": \"asset\", \"assetType\": \"image\", \"assetId\": \"$picture\", \"fileName\": \"kept.png\", \"title\": \"Kept picture\"}" >/dev/null
  for _ in $(seq 30); do
    found && exit 0
    sleep 2
  done
  echo "the search never found the note" >&2
  exit 1
  ;;
verify)
  login
  list=$(api lists | jq -re '.lists[] | select(.name == "Kept list") | .id') || { echo "the list is gone" >&2; exit 1; }
  api "lists/$list/bookmarks?includeContent=true" | jq -e 'any(.bookmarks[]; .title == "Kept note" and .content.text == "Kept text about marmalade")' >/dev/null || { echo "the note is gone" >&2; exit 1; }
  picture=$(api bookmarks | jq -re '.bookmarks[] | select(.title == "Kept picture") | .content.assetId') || { echo "the picture is gone" >&2; exit 1; }
  api "assets/$picture" | head -c 4 | grep -q PNG || { echo "the picture lost its file" >&2; exit 1; }
  found || { echo "the search does not find the note" >&2; exit 1; }
  ;;
esac
