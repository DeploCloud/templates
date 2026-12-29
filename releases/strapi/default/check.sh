#!/bin/sh
# The first admin, then an article and a file in the media library, through the API of the app's own panel.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
articles=content-manager/collection-types/api::article.article
case $1 in
seed)
  token=$(json admin/register-admin --data '{"firstname": "Keeper", "lastname": "Deplo", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.token)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  api upload -F "files=@$file;type=text/plain;filename=kept.txt" >/dev/null
  json "$articles" --data '{"title": "Kept article", "description": "Kept text"}' >/dev/null
  ;;
verify)
  token=$(json admin/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.token) || { echo "cannot log in" >&2; exit 1; }
  api "$articles" | jq -e '.results[] | select(.title == "Kept article" and .description == "Kept text")' >/dev/null || { echo "the article is gone" >&2; exit 1; }
  path=$(api upload/files | jq -re '.results[] | select(.name == "kept.txt") | .url') || { echo "the file is not listed" >&2; exit 1; }
  [ "$(api "${path#/}")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
