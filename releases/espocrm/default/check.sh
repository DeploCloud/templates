#!/bin/sh
# A field added to the contacts, a contact that uses it, a document with its file, and an API user whose secret still
# signs a request, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-espocrm-1" printenv ADMIN_PASSWORD)
call() {
  path=$1
  shift
  curl -sS --fail-with-body -m 90 -H "Content-Type: application/json" "$url/api/v1/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
api() { call "$@" -u "admin:$password"; }
for _ in $(seq 20); do
  api App/user 2>/dev/null | jq -e '.user.userName == "admin"' >/dev/null && in=yes && break
  sleep 3
done
[ -n "${in:-}" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api Admin/fieldManager/Contact --data '{"name": "kept", "type": "varchar"}' >/dev/null
  api Contact --data '{"firstName": "Kept", "lastName": "Contact", "emailAddress": "contact@example.com", "cKept": "Kept value"}' >/dev/null
  file=$(api Attachment --data "{\"name\": \"kept.txt\", \"type\": \"text/plain\", \"role\": \"Attachment\", \"relatedType\": \"Document\", \"field\": \"file\",
    \"file\": \"data:text/plain;base64,$(printf 'Kept file' | base64)\"}" | jq -re .id)
  api Document --data "{\"name\": \"Kept document\", \"status\": \"Active\", \"publishDate\": \"2026-01-02\", \"fileId\": \"$file\", \"fileName\": \"kept.txt\"}" >/dev/null
  api User --data '{"type": "api", "userName": "keeper", "authMethod": "Hmac", "isActive": true}' >/dev/null
  ;;
verify)
  contact=$(api Contact | jq -re '.list[] | select(.name == "Kept Contact") | .id') || { echo "the contact is gone" >&2; exit 1; }
  api "Contact/$contact" | jq -e '.cKept == "Kept value" and .emailAddress == "contact@example.com"' >/dev/null || { echo "the added field or its value is gone" >&2; exit 1; }
  document=$(api Document | jq -re '.list[] | select(.name == "Kept document") | .id') || { echo "the document is gone" >&2; exit 1; }
  file=$(api "Document/$document" | jq -re .fileId)
  [ "$(api "Attachment/file/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  user=$(api "User?primaryFilter=activeApi" | jq -re '.list[] | select(.userName == "keeper") | .id') || { echo "the API user is gone" >&2; exit 1; }
  user=$(api "User/$user")
  hash=$(printf 'GET /App/user' | openssl dgst -sha256 -hmac "$(echo "$user" | jq -re .secretKey)" -r | cut -d ' ' -f 1)
  call App/user -H "X-Hmac-Authorization: $(printf '%s:%s' "$(echo "$user" | jq -re .apiKey)" "$hash" | base64 -w 0)" | jq -e '.user.userName == "keeper"' >/dev/null ||
    { echo "the API user's secret is gone" >&2; exit 1; }
  ;;
esac
