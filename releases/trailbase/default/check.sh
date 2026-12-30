#!/bin/sh
# A table with its API, a record with a file, and a user who reads them, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
login() {
  curl -fsS -m 30 -H "Content-Type: application/json" "$url/api/auth/v1/login" --data "{\"email\": \"$1\", \"password\": \"$2\"}" >"$work/login" || { echo "cannot log in as $1" >&2; exit 1; }
  token=$(jq -re .auth_token "$work/login")
  csrf=$(jq -re .csrf_token "$work/login")
}
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "CSRF-Token: $csrf" "$url/api/$path" "$@"
}
# The start sets the admin's password a moment after the app answers.
admin() {
  for _ in $(seq 30); do
    (login admin@localhost "$(docker exec "$3-trailbase-1" printenv ADMIN_PASSWORD)") 2>/dev/null && break
    sleep 1
  done
  login admin@localhost "$(docker exec "$3-trailbase-1" printenv ADMIN_PASSWORD)"
}
admin "$@"
case $1 in
seed)
  json="Content-Type: application/json"
  api _admin/query -H "$json" --data "{\"allow_schema_alteration\": true, \"query\": \"CREATE TABLE kept (id INTEGER PRIMARY KEY, text TEXT NOT NULL, file TEXT CHECK(jsonschema('std.FileUpload', file))) STRICT\"}" >/dev/null
  api _admin/user -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "verified": true, "admin": false}' >/dev/null
  api _admin/config -H "Content-Type: text/plain" >"$work/config"
  sed '0,/config *:\{0,1\} *{/s//&\n  record_apis { name: "kept" table_name: "kept" acl_authenticated: [CREATE, READ] }/' "$work/config" >"$work/changed"
  api _admin/config -H "Content-Type: text/plain" --data-binary "@$work/changed" >/dev/null || { cat "$work/changed" >&2; exit 1; }
  login keeper@example.com Kept-by-Deplo-2026
  printf 'Kept file' >"$work/kept.txt"
  api records/v1/kept -F text="Kept text" -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  login keeper@example.com Kept-by-Deplo-2026
  id=$(api records/v1/kept | jq -re '.records[] | select(.text == "Kept text") | .id') || { echo "the record is gone" >&2; exit 1; }
  [ "$(api "records/v1/kept/$id/file/file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
