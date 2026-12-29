#!/bin/sh
# A file on the admin's desktop and a value in the key-value store, through the API the app's page uses.
set -eu
url=$2
password=$(docker exec "$3-puter-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: api.app.example.com" -H "X-Forwarded-Proto: https" -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/$path" "$@"
}
kv() {
  answer=$(api drivers/call --data "{\"interface\": \"puter-kvstore\", \"method\": \"$1\", \"args\": $2}")
  printf '%s' "$answer" | jq -ce 'select(.success) | .result' || { echo "$answer" >&2; return 1; }
}
token=$(curl -fsS -m 30 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Content-Type: application/json" "$url/login" \
  --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api fs/write --data '{"fileMetadata": {"path": "/admin/Desktop/kept.txt", "size": 9, "contentType": "text/plain"}, "fileContent": "Kept file"}' >/dev/null
  kv set '{"key": "kept", "value": "Kept value"}' >/dev/null
  ;;
verify)
  [ "$(api "fs/read?path=/admin/Desktop/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  kv get '{"key": "kept"}' | jq -e '. == "Kept value"' >/dev/null || { echo "the value is gone" >&2; exit 1; }
  ;;
esac
