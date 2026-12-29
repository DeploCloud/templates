#!/bin/sh
# An account and a table with a record and its attached file, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  json auth/signup --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  space=$(json space --data '{"name": "Kept space"}' | jq -re .id)
  base=$(json base --data "{\"spaceId\": \"$space\", \"name\": \"Kept base\"}" | jq -re .id)
  table=$(json "base/$base/table/" --data '{
    "name": "Kept table", "fieldKeyType": "name",
    "fields": [{"name": "Name", "type": "singleLineText"}, {"name": "File", "type": "attachment"}],
    "records": [{"fields": {"Name": "Kept record"}}]
  }')
  printf 'Kept file' >"$work/kept.txt"
  api "table/$(echo "$table" | jq -re .id)/record/$(echo "$table" | jq -re '.records[0].id')/$(echo "$table" | jq -re '.fields[] | select(.name == "File") | .id')/uploadAttachment" \
    -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  json auth/signin --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  base=$(api base/access/all | jq -re '.[] | select(.name == "Kept base") | .id') || { echo "the base is gone" >&2; exit 1; }
  table=$(api "base/$base/table" | jq -re '.[] | select(.name == "Kept table") | .id') || { echo "the table is gone" >&2; exit 1; }
  file=$(api "table/$table/record" | jq -re '.records[].fields | select(.Name == "Kept record") | .File[0].presignedUrl') || { echo "the record is gone" >&2; exit 1; }
  [ "$(api "${file#*/api/}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
