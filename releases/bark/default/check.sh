#!/bin/sh
# Two phones, registered the way the Bark app does. The app gives a phone a key, the one in all of its owner's push links,
# and never shows it or the phone's token again: the second phone's token holds the first one's key, read from the app's file.
set -eu
url=$2
phone=$(printf '%064d' 2026)
register() { curl -fsS -m 30 "$url/register" -H "Content-Type: application/json" --data "{\"device_token\": \"$1\"}" | jq -re .data.device_key; }
case $1 in
seed)
  register "kept-$(register "$phone")-kept" >/dev/null
  ;;
verify)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  docker exec "$3-bark-1" cat /data/bark.db >"$file"
  key=$(grep -aoE 'kept-[A-Za-z0-9]+-kept' "$file" | head -n 1 | cut -d - -f 2)
  [ -n "$key" ] || { echo "the second phone is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/register/$key" | jq -e '.code == 200' >/dev/null || { echo "the first phone's key is gone" >&2; exit 1; }
  grep -aqE "$key[^A-Za-z0-9]+\"token\":\"$phone\"" "$file" || { echo "the first phone's token is gone" >&2; exit 1; }
  ;;
esac
