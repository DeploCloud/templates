#!/bin/sh
# An account and a page with an attached file, through the app's own API.
set -eu
url=$2/api
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
for _ in $(seq 60); do
  api health >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  json auth/setup --data '{"workspaceName": "Kept workspace", "name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  space=$(json spaces --data '{}' | jq -re '.data.items[0].id')
  page=$(json pages/create --data "{\"spaceId\": \"$space\", \"title\": \"Kept page\", \"content\": \"Kept text\", \"format\": \"markdown\"}" | jq -re .data.id)
  file=$(printf 'Kept file' | api files/upload -F "pageId=$page" -F "file=@-;filename=kept.txt;type=text/plain" | jq -re '(.data // .).id')
  json pages/update --data "{\"pageId\": \"$page\", \"operation\": \"append\", \"format\": \"markdown\", \"content\": \"[kept.txt](/api/files/$file/kept.txt)\"}" >/dev/null
  ;;
verify)
  json auth/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  page=$(json pages/recent --data '{}' | jq -re '.data.items[] | select(.title == "Kept page") | .id') || { echo "the page is gone" >&2; exit 1; }
  text=$(json pages/info --data "{\"pageId\": \"$page\", \"format\": \"markdown\"}" | jq -re .data.content)
  case $text in *"Kept text"*) ;; *) echo "the page lost its text: $text" >&2; exit 1 ;; esac
  file=$(echo "$text" | grep -o 'files/[0-9a-f-]*/kept.txt') || { echo "the page lost its file: $text" >&2; exit 1; }
  [ "$(api "$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
