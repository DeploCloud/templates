#!/bin/sh
# A database with a document and its attachment, through the app's own API.
set -eu
password=$(docker exec "$3-couchdb-1" printenv COUCHDB_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api kept -X PUT >/dev/null
  api kept/note -X PUT --data "{\"text\": \"Kept text\", \"_attachments\": {\"kept.txt\": {\"content_type\": \"text/plain\", \"data\": \"$(printf 'Kept file' | base64)\"}}}" >/dev/null
  ;;
verify)
  api kept/note | jq -e '.text == "Kept text"' >/dev/null || { echo "the document is gone" >&2; exit 1; }
  [ "$(api kept/note/kept.txt)" = "Kept file" ] || { echo "its attachment is gone" >&2; exit 1; }
  ;;
esac
