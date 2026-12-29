#!/bin/sh
# The first setup, then a document with a table, a formula and an attached file, through the app's own API.
set -eu
url=$2
key=$(docker exec "$3-grist-1" printenv GRIST_BOOT_KEY)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -b "$jar" -c "$jar" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "X-Requested-With: XMLHttpRequest" "$url$path" "$@"
}
json="Content-Type: application/json"
web /boot/login -H "$json" --data "{\"bootKey\": \"$key\", \"adminEmail\": \"keeper@example.com\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
org=$(web /api/orgs | jq -re '.[0].id')
case $1 in
seed)
  web /api/install/prefs -X PATCH -H "$json" --data '{"envVars": {"GRIST_IN_SERVICE": "true"}}' >/dev/null
  space=$(web "/api/orgs/$org/workspaces" -H "$json" --data '{"name": "Kept workspace"}' | jq -re .)
  doc=$(web "/api/workspaces/$space/docs" -H "$json" --data '{"name": "Kept document"}' | jq -re .)
  file=$(printf 'Kept file' | web "/api/docs/$doc/attachments" -F "upload=@-;filename=kept.txt;type=text/plain" | jq -re '.[0]')
  web "/api/docs/$doc/tables" -H "$json" --data '{"tables": [{"id": "Kept", "columns": [
    {"id": "Text", "fields": {"type": "Text"}}, {"id": "File", "fields": {"type": "Attachments"}},
    {"id": "Loud", "fields": {"type": "Any", "isFormula": true, "formula": "$Text.upper()"}}]}]}' >/dev/null
  web "/api/docs/$doc/tables/Kept/records" -H "$json" --data "{\"records\": [{\"fields\": {\"Text\": \"Kept text\", \"File\": [\"L\", $file]}}]}" >/dev/null
  ;;
verify)
  web /api/profile/user | jq -e '.email == "keeper@example.com"' >/dev/null || { echo "the account is gone" >&2; exit 1; }
  doc=$(web "/api/orgs/$org/workspaces" | jq -re '.[].docs[] | select(.name == "Kept document") | .id') || { echo "the document is gone" >&2; exit 1; }
  row=$(web "/api/docs/$doc/tables/Kept/records" | jq -ce '.records[0].fields') || { echo "the table is gone" >&2; exit 1; }
  echo "$row" | jq -e '.Text == "Kept text" and .Loud == "KEPT TEXT"' >/dev/null || { echo "the row or its formula is gone: $row" >&2; exit 1; }
  [ "$(web "/api/docs/$doc/attachments/$(echo "$row" | jq -re '.File[1]')/download")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
