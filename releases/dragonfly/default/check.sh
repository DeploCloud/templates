#!/bin/sh
# A text, a list and a key that expires, through the app's own HTTP API. Nothing asks it to save: it must do so when it stops.
set -eu
url=$2
password=$(docker exec "$3-dragonfly-1" printenv DFLY_requirepass)
api() { curl -fsS -m 30 -u "default:$password" "$url/api" --data "$1" | jq -ce 'select(has("result")) | .result'; }
case $1 in
seed)
  api '["SET", "kept", "Kept text"]' >/dev/null
  api '["RPUSH", "kept:list", "Kept one", "Kept two"]' >/dev/null
  api '["SET", "kept:expires", "Kept for a day", "EX", "86400"]' >/dev/null
  ;;
verify)
  [ "$(api '["GET", "kept"]')" = '"Kept text"' ] || { echo "the text is gone" >&2; exit 1; }
  [ "$(api '["LRANGE", "kept:list", "0", "-1"]')" = '["Kept one","Kept two"]' ] || { echo "the list is gone" >&2; exit 1; }
  left=$(api '["TTL", "kept:expires"]')
  [ "$left" -gt 80000 ] && [ "$left" -le 86400 ] || { echo "the key lost its expiry: $left" >&2; exit 1; }
  ;;
esac
