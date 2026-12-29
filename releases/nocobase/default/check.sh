#!/bin/sh
# A table with a record, and a secret that names the folder of an uploaded file, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-nocobase-1" printenv INIT_ROOT_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "X-Authenticator: basic" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
# It restarts by itself during its first setup.
for _ in $(seq 60); do
  token=$(curl -fsS -m 30 -H "X-Authenticator: basic" -H "Content-Type: application/json" "$url/api/auth:signIn" --data "{\"account\": \"admin\", \"password\": \"$password\"}" 2>/dev/null | jq -re .data.token) && break
  sleep 2
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
upload() { printf '%s' "$1" | api "attachments:create?attachmentField=" -F "file=@-;filename=kept.txt;type=text/plain" | jq -ce .data; }
case $1 in
seed)
  json collections:create --data '{"name": "kept", "title": "Kept table", "autoGenId": true, "fields": [
    {"name": "title", "type": "string", "interface": "input"}, {"name": "file", "type": "string", "interface": "input"}
  ]}' >/dev/null
  json environmentVariables:create --data '{"name": "KEPT_FOLDER", "type": "secret", "value": "kept-secret"}' >/dev/null
  storage=$(api storages:list | jq -re '.data[] | select(.type == "local") | .id' | head -n 1)
  json "storages:update?filterByTk=$storage" --data '{"path": "{{$env.KEPT_FOLDER}}"}' >/dev/null
  file=$(upload "Kept file")
  link=$(echo "$file" | jq -re 'select(.path == "kept-secret") | .url') || { echo "the file is in another folder: $file" >&2; exit 1; }
  json kept:create --data "{\"title\": \"Kept record\", \"file\": \"$link\"}" >/dev/null
  ;;
verify)
  file=$(api kept:list | jq -re '.data[] | select(.title == "Kept record") | .file') || { echo "the record is gone" >&2; exit 1; }
  [ "$(curl -fsSL -m 30 -H "Authorization: Bearer $token" "$url/${file#/}")" = "Kept file" ] || { echo "its file is gone: $file" >&2; exit 1; }
  upload "Another file" | jq -e '.path == "kept-secret"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
