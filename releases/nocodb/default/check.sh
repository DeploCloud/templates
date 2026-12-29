#!/bin/sh
# An account and a base whose table has a record with a file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "xc-auth: ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
account='{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
case $1 in
seed)
  token=$(json api/v2/auth/user/signup --data "$account" | jq -re .token)
  base=$(json api/v2/meta/bases --data '{"title": "Kept base"}' | jq -re .id)
  table=$(json "api/v2/meta/bases/$base/tables" --data '{"table_name": "kept", "title": "Kept", "columns": [
    {"column_name": "id", "title": "Id", "uidt": "ID"},
    {"column_name": "title", "title": "Title", "uidt": "SingleLineText"},
    {"column_name": "file", "title": "File", "uidt": "Attachment"}
  ]}' | jq -re .id)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  files=$(api "api/v2/storage/upload?path=kept" -F "file=@$file;type=text/plain;filename=kept.txt")
  json "api/v2/tables/$table/records" --data "{\"Title\": \"Kept text\", \"File\": $files}" >/dev/null
  ;;
verify)
  token=$(json api/v2/auth/user/signin --data "$account" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
  base=$(api api/v2/meta/bases/ | jq -re '.list[] | select(.title == "Kept base") | .id') || { echo "the base is gone" >&2; exit 1; }
  table=$(api "api/v2/meta/bases/$base/tables" | jq -re '.list[] | select(.title == "Kept") | .id') || { echo "the table is gone" >&2; exit 1; }
  record=$(api "api/v2/tables/$table/records" | jq -ce '.list[] | select(.Title == "Kept text")') || { echo "the record is gone" >&2; exit 1; }
  path=$(echo "$record" | jq -re '.File[0] | .signedPath // .path') || { echo "its file is not listed: $record" >&2; exit 1; }
  [ "$(api "$path")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
