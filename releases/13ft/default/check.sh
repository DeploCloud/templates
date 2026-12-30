#!/bin/sh
# Keeps no data: the gate refuses who has no password, and lets the user read a page the app fetches.
set -eu
[ "$1" != seed ] || exit 0
password=$(docker exec "$3-13ft-auth-1" printenv ADMIN_PASSWORD)
for _ in $(seq 30); do
  code=$(curl -s -m 10 -o /dev/null -w '%{http_code}' -u "admin:$password" "$2/") || true
  [ "$code" != 200 ] || break
  sleep 1
done
[ "$(curl -s -m 10 -o /dev/null -w '%{http_code}' "$2/")" = 401 ] || { echo "it opens without a password" >&2; exit 1; }
# The app opens no private address, so the page has to come from the internet.
for _ in 1 2 3 4 5; do
  page=$(curl -fsS -m 60 -u "admin:$password" "$2/article" --data-urlencode "link=https://example.com/") || page=
  case $page in *"Example Domain"*) exit 0 ;; esac
  sleep 5
done
echo "it does not show the page: $(echo "$page" | head -c 600)" >&2
exit 1
