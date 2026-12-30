#!/bin/sh
# An account, a table with a row and an uploaded file, and the token another app reads it with, through the app's own API.
set -eu
url=$2
token=
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" ${token:+-H "Authorization: JWT $token"} "$url/$path" "$@"
}
row() { curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Authorization: Token $1" "$url/api/database/rows/table/$2/?user_field_names=true"; }
case $1 in
seed)
  token=$(api api/user/ --json '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "authenticate": true}' | jq -re '.access_token // .token')
  workspace=$(api api/workspaces/ | jq -re '.[0].id // empty') || workspace=$(api api/workspaces/ --json '{"name": "Kept workspace"}' | jq -re .id)
  database=$(api "api/applications/workspace/$workspace/" --json '{"type": "database", "name": "Kept database"}' | jq -re .id)
  key=$(api api/database/tokens/ --json "{\"name\": \"Kept token\", \"workspace\": $workspace}" | jq -re .key)
  table=$(api "api/database/tables/database/$database/" --json "{\"name\": \"Kept table\", \"data\": [[\"Name\", \"Key\"], [\"Kept row\", \"$key\"]], \"first_row_header\": true}" | jq -re .id)
  api "api/database/fields/table/$table/" --json '{"name": "File", "type": "file"}' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  name=$(api api/user-files/upload-file/ -F "file=@$file;type=text/plain;filename=kept.txt" | jq -re .name)
  id=$(row "$key" "$table" | jq -re '.results[] | select(.Name == "Kept row") | .id')
  api "api/database/rows/table/$table/$id/?user_field_names=true" -X PATCH --json "{\"File\": [{\"name\": \"$name\", \"visible_name\": \"kept.txt\"}]}" >/dev/null
  ;;
verify)
  token=$(api api/user/token-auth/ --json '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re '.access_token // .token') || { echo "cannot log in" >&2; exit 1; }
  table=$(api api/applications/ | jq -re '.[] | select(.name == "Kept database") | .tables[] | select(.name == "Kept table") | .id') || { echo "the table is gone" >&2; exit 1; }
  key=$(api api/database/tokens/ | jq -re '.[] | select(.name == "Kept token") | .key') || { echo "the token is gone" >&2; exit 1; }
  row=$(row "$key" "$table" | jq -ce --arg key "$key" '.results[] | select(.Name == "Kept row" and .Key == $key)') || { echo "the row is gone or the token is another one" >&2; exit 1; }
  file=$(printf '%s' "$row" | jq -re '.File[0].name') || { echo "its file is gone" >&2; exit 1; }
  [ "$(api "media/user_files/$file")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
