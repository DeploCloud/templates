#!/bin/sh
# An account and an organization with a document and its tag, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  json auth/sign-up/email --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  organization=$(json organizations --data '{"name": "Kept organization"}' | jq -re .organization.id)
  document=$(printf 'Kept file' | api "organizations/$organization/documents" -F "file=@-;filename=kept.txt;type=text/plain" | jq -re .document.id)
  tag=$(json "organizations/$organization/tags" --data '{"name": "Kept tag", "color": "#ff0000", "description": "Kept text"}' | jq -re .tag.id)
  json "organizations/$organization/documents/$document/tags" --data "{\"tagId\": \"$tag\"}" >/dev/null
  ;;
verify)
  json auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  organization=$(api organizations | jq -re '.organizations[] | select(.name == "Kept organization") | .id') || { echo "the organization is gone" >&2; exit 1; }
  document=$(api "organizations/$organization/documents" | jq -re '.documents[] | select(.name == "kept.txt" and any(.tags[]; .name == "Kept tag")) | .id') || { echo "the document or its tag is gone" >&2; exit 1; }
  [ "$(api "organizations/$organization/documents/$document/file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
