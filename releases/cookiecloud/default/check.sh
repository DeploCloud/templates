#!/bin/sh
# The cookies of a browser, encrypted and sent the way the extension does, and read back with their password.
set -eu
url=$2
uuid=keptbydeplo2026
password=Kept-by-Deplo-2026
case $1 in
seed)
  key=$(printf '%s-%s' "$uuid" "$password" | md5sum | cut -c1-16)
  data='{"cookie_data": {"example.com": [{"name": "kept", "value": "Kept cookie", "domain": "example.com", "path": "/"}]}, "local_storage_data": {"example.com": {"kept": "Kept text"}}}'
  encrypted=$(printf '%s' "$data" | openssl enc -aes-256-cbc -md md5 -salt -a -A -pass "pass:$key" 2>/dev/null)
  curl -fsS -m 30 "$url/update" -H "Content-Type: application/json" --data "{\"uuid\": \"$uuid\", \"encrypted\": \"$encrypted\"}" | jq -e '.action == "done"' >/dev/null
  ;;
verify)
  curl -fsS -m 30 "$url/get/$uuid" -H "Content-Type: application/json" --data "{\"password\": \"$password\"}" |
    jq -e '.cookie_data["example.com"][0].value == "Kept cookie" and .local_storage_data["example.com"].kept == "Kept text"' >/dev/null ||
    { echo "the cookies are gone" >&2; exit 1; }
  ;;
esac
