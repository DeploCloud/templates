#!/bin/sh
# An account, a project with a row, a file and an encrypted variable, through the app's own API.
set -eu
# The page is on another service than the API.
url=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$3-appwrite-1" | cut -d ' ' -f 1)/v1
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "Origin: https://app.example.com" -H "X-Appwrite-Project: ${project:-console}" -H "X-Appwrite-Mode: ${mode:-default}" \
    -H "Cookie: ${session:-}" -H "Content-Type: ${type:-application/json}" "$url/$path" "$@"
}
login() {
  session=$(api account/sessions/email -D - -o /dev/null --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | tr -d '\r' | sed -n 's/^[Ss]et-[Cc]ookie: \(a_session_console=[^;]*\).*/\1/p' | head -n 1)
  [ -n "$session" ] || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api account --data '{"userId": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "name": "Keeper"}' >/dev/null
  login
  api teams --data '{"teamId": "kept", "name": "Kept team"}' >/dev/null
  api projects --data '{"projectId": "kept", "name": "Kept project", "teamId": "kept", "region": "default"}' >/dev/null
  project=kept mode=admin
  api project/variables --data '{"variableId": "kept", "key": "KEPT_KEY", "value": "kept-secret", "secret": false}' >/dev/null
  api tablesdb --data '{"databaseId": "kept", "name": "Kept database"}' >/dev/null
  api tablesdb/kept/tables --data '{"tableId": "kept", "name": "Kept table", "columns": [{"key": "text", "type": "varchar", "size": 64, "required": true}]}' >/dev/null
  for _ in $(seq 30); do
    api tablesdb/kept/tables/kept/rows --data '{"rowId": "kept", "data": {"text": "Kept text"}}' >/dev/null 2>&1 && break
    sleep 2
  done
  api storage/buckets --data '{"bucketId": "kept", "name": "Kept bucket"}' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  type=multipart/form-data
  api storage/buckets/kept/files -F fileId=kept -F "file=@$file;type=text/plain;filename=kept.txt" >/dev/null
  ;;
verify)
  login
  project=kept mode=admin
  api project/variables/kept | jq -e '.value == "kept-secret"' >/dev/null || { echo "the variable is gone" >&2; exit 1; }
  api tablesdb/kept/tables/kept/rows/kept | jq -e '.text == "Kept text"' >/dev/null || { echo "the row is gone" >&2; exit 1; }
  [ "$(api storage/buckets/kept/files/kept/download)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
