#!/bin/sh
# The admin account and an app with a table, a row and its file, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 90 -b "$jar" -c "$jar" -H "x-csrf-token: ${csrf:-}" -H "x-budibase-app-id: ${app:-}" "$url/api/$path" "$@"
}
json="Content-Type: application/json"
login() {
  api global/auth/default/login -H "$json" --data '{"username": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  csrf=$(api global/self | jq -re .csrfToken)
}
case $1 in
seed)
  api global/users/init -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "tenantId": "default"}' >/dev/null
  login
  app=$(api applications -F "name=Kept app" -F url=/kept | jq -re .appId)
  table=$(api tables -H "$json" --data '{"name": "Kept table", "type": "table", "sourceId": "bb_internal", "sourceType": "internal", "primaryDisplay": "Text", "schema": {
    "Text": {"name": "Text", "type": "string", "constraints": {"type": "string"}},
    "File": {"name": "File", "type": "attachment_single", "constraints": {}}
  }}' | jq -re ._id)
  file=$(printf 'Kept file' | api attachments/process -F "file=@-;filename=kept.txt;type=text/plain" | jq -ce '.[0]')
  api "$table/rows" -H "$json" --data "{\"tableId\": \"$table\", \"Text\": \"Kept text\", \"File\": $file}" >/dev/null
  ;;
verify)
  login
  app=$(api "applications?status=all" | jq -re '.[] | select(.name == "Kept app") | .appId') || { echo "the app is gone" >&2; exit 1; }
  table=$(api tables | jq -re '.[] | select(.name == "Kept table") | ._id') || { echo "the table is gone" >&2; exit 1; }
  file=$(api "$table/rows" | jq -re '.[] | select(.Text == "Kept text") | .File.url') || { echo "the row is gone" >&2; exit 1; }
  file=/${file#*://*/}
  [ "$(curl -fsS -m 30 -b "$jar" -H "Host: app.example.com" "$url/${file##/}")" = "Kept file" ] || { echo "its file is gone: $file" >&2; exit 1; }
  ;;
esac
