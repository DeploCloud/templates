#!/bin/sh
# The first account, a link with a click and a link with a password, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Host: app.example.com" -H "Cookie: token=${token:-}" -H "Content-Type: application/json" "$url/$path" "$@"
}
follow() { api keptlink -A "Mozilla/5.0 (X11; Linux x86_64) Chrome/140.0.0.0" -o /dev/null -w '%{redirect_url}'; }
clicks() { api api/links | jq -e 'any(.data[]; .address == "keptlink" and (.visit_count | tonumber) >= 1)' >/dev/null; }
account='{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
case $1 in
seed)
  api api/auth/create-admin --data "$account" >/dev/null
  token=$(api api/auth/login --data "$account" | jq -re .token)
  api api/links --data '{"target": "https://example.com/kept", "customurl": "keptlink", "description": "Kept link"}' >/dev/null
  api api/links --data '{"target": "https://example.com/locked", "customurl": "keptlocked", "password": "kept-secret"}' >/dev/null
  follow >/dev/null
  for _ in $(seq 20); do
    ! clicks || break
    sleep 1
  done
  ;;
verify)
  token=$(api api/auth/login --data "$account" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
  api api/links | jq -e 'any(.data[]; .address == "keptlink" and .description == "Kept link")' >/dev/null || { echo "the link is gone" >&2; exit 1; }
  clicks || { echo "its clicks are gone" >&2; exit 1; }
  [ "$(follow)" = https://example.com/kept ] || { echo "the link leads nowhere" >&2; exit 1; }
  id=$(api api/links | jq -re '.data[] | select(.address == "keptlocked" and .password) | .id') || { echo "the locked link is gone" >&2; exit 1; }
  [ "$(api "api/links/$id/protected" --data '{"password": "kept-secret"}' | jq -r .target)" = https://example.com/locked ] || { echo "its password is gone" >&2; exit 1; }
  ;;
esac
