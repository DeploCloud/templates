#!/bin/sh
# A second account and a bookmark with its tag, its text and its offline copy, through the app's own API.
set -eu
url=$2
password=$(docker inspect "$3-shiori-setup-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ADMIN_PASSWORD=//p')
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "X-Shiori-Response-Format: new" -H "Content-Type: application/json" "$url/$path" "$@"
}
login() { api api/v1/auth/login --data "{\"username\": \"$1\", \"password\": \"$2\"}" | jq -re '.token // .message.token'; }
# The generated password is set a moment after the start.
for _ in $(seq 30); do
  token=$(login shiori "$password" 2>/dev/null) && break
  sleep 1
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
! login shiori gopher >/dev/null 2>&1 || { echo "the known password still works" >&2; exit 1; }
case $1 in
seed)
  api api/v1/accounts --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "owner": true}' >/dev/null
  text="Kept text. $(printf 'This page is saved with everything that is written in it, so it can be read again. %.0s' $(seq 12))"
  jq -n --arg html "<html><head><title>Kept page</title></head><body><article><h1>Kept page</h1><p>$text</p><p>$text</p></article></body></html>" \
    '{url: "https://example.com/kept", title: "Kept page", excerpt: "Kept excerpt", tags: [{name: "kept"}], html: $html}' |
    api api/bookmarks/ext --data @- >/dev/null
  ;;
verify)
  token=$(login keeper Kept-by-Deplo-2026) || { echo "the account is gone" >&2; exit 1; }
  id=$(api "api/bookmarks?tags=kept" | jq -re '.bookmarks[] | select(.title == "Kept page" and .url == "https://example.com/kept") | .id') || { echo "the bookmark is gone" >&2; exit 1; }
  api "api/v1/bookmarks/$id/readable" | grep -q "Kept text" || { echo "its text is gone" >&2; exit 1; }
  api "bookmark/$id/archive/file/" --compressed | grep -q "Kept text" || { echo "its offline copy is gone" >&2; exit 1; }
  ;;
esac
