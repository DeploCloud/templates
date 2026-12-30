#!/bin/sh
# A note with a tag and an attached picture, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-flatnotes-1" printenv FLATNOTES_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
token=$(api token -H "Content-Type: application/json" --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  file=$(echo "$picture" | base64 -d | api attachments -F "file=@-;filename=kept.png;type=image/png" | jq -re .url)
  api notes -H "Content-Type: application/json" --data "{\"title\": \"Kept note\", \"content\": \"Kept text #kept ![]($file)\"}" >/dev/null
  ;;
verify)
  note=$(api "notes/Kept%20note" | jq -re .content) || { echo "the note is gone" >&2; exit 1; }
  file=$(echo "$note" | sed -n 's/^Kept text #kept !\[\](attachments\/\(.*\))$/\1/p')
  [ -n "$file" ] || { echo "the note changed: $note" >&2; exit 1; }
  [ "$(api "attachments/$file" | base64 -w 0)" = "$picture" ] || { echo "the picture is gone" >&2; exit 1; }
  api "search?term=%23kept" | jq -e 'any(.[]; .title == "Kept note")' >/dev/null || { echo "the note is not found by its tag" >&2; exit 1; }
  ;;
esac
