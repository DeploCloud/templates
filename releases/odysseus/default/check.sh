#!/bin/sh
# A note, a memory, an uploaded file, a service's key and a document the assistant can search, through the app's own API.
set -eu
password=$(docker exec "$3-odysseus-1" printenv ODYSSEUS_ADMIN_PASSWORD)
url=$2
project=$3
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 200 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
json="Content-Type: application/json"
api auth/login -H "$json" --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -e .ok >/dev/null || { echo "cannot log in" >&2; exit 1; }
# The app itself searches this store only when a model answers.
chroma() { docker exec "$project-odysseus-1" curl -fsS -m 30 -H "$json" "http://odysseus-chromadb:8000/api/v2/tenants/default_tenant/databases/default_database/collections$1" ${2:+--data "$2"}; }
case $1 in
seed)
  file=$(printf 'Kept file' | api upload -F "files=@-;type=text/plain;filename=kept.txt" | jq -re '.files[0].id')
  api notes -H "$json" --data "{\"title\": \"Kept note\", \"content\": \"$file\"}" >/dev/null
  api memory/add -H "$json" --data '{"text": "Kept memory", "category": "fact"}' >/dev/null
  api auth/integrations -H "$json" --data '{"name": "Kept service", "base_url": "https://kept.example.com", "auth_type": "bearer", "api_key": "Kept-by-Deplo-2026"}' >/dev/null
  indexed=$(printf 'Kept document' | api personal/upload -F "files=@-;type=text/plain;filename=kept.txt")
  echo "$indexed" | jq -e '.indexed_count == 1' >/dev/null || { echo "no document: $indexed" >&2; exit 1; }
  ;;
verify)
  file=$(api notes | jq -re '.notes[] | select(.title == "Kept note") | .content') || { echo "the note is gone" >&2; exit 1; }
  [ "$(api "upload/$file")" = "Kept file" ] || { echo "the uploaded file is gone" >&2; exit 1; }
  api memory | jq -e 'any(.memory[]; .text == "Kept memory")' >/dev/null || { echo "the memory is gone" >&2; exit 1; }
  api auth/integrations | jq -e 'any(.integrations[]; .name == "Kept service" and .api_key == "Kept****")' >/dev/null || { echo "the service is gone" >&2; exit 1; }
  for id in $(chroma "" | jq -r '.[].id'); do
    ! chroma "/$id/get" '{"include": ["documents"]}' | jq -e 'any(.documents[]?; . == "Kept document")' >/dev/null || exit 0
  done
  echo "the document is gone from the search" >&2
  exit 1
  ;;
esac
