#!/bin/sh
# A comment, sent the way a visitor's page does.
set -eu
site=https://blog.example.com
[ "$1" != inputs ] || { echo "ISSO_HOST=$site"; exit; }
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Origin: $site" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api "new?uri=%2Fkept%2F" --data '{"text": "Kept comment", "author": "Keeper", "title": "Kept page"}' >/dev/null
  ;;
verify)
  api "?uri=%2Fkept%2F" | jq -e '.replies[] | select((.text | contains("Kept comment")) and .author == "Keeper")' >/dev/null ||
    { echo "the comment is gone" >&2; exit 1; }
  ;;
esac
