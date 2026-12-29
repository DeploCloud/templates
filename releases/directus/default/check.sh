#!/bin/sh
# The first admin, then a collection with an item and an uploaded file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(curl -fsS -m 30 -H "Content-Type: application/json" "$url/auth/login" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.access_token) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  curl -fsS -m 60 -H "Content-Type: application/json" "$url/server/setup" --data '{"admin": {"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "first_name": "Keeper"}}' >/dev/null
  login
  json collections --data '{"collection": "kept", "schema": {}, "meta": {}, "fields": [
    {"field": "id", "type": "integer", "schema": {"is_primary_key": true, "has_auto_increment": true}, "meta": {}},
    {"field": "title", "type": "string", "schema": {}, "meta": {}}, {"field": "file", "type": "uuid", "schema": {}, "meta": {}}
  ]}' >/dev/null
  file=$(printf 'Kept file' | api files -F "title=Kept file" -F "file=@-;filename=kept.txt;type=text/plain" | jq -re .data.id)
  json items/kept --data "{\"title\": \"Kept title\", \"file\": \"$file\"}" >/dev/null
  ;;
verify)
  login
  file=$(api items/kept | jq -re '.data[] | select(.title == "Kept title") | .file') || { echo "the item is gone" >&2; exit 1; }
  [ "$(api "assets/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
