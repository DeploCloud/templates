#!/bin/sh
# A short link with a tag, a rule for one language and a visit, through the app's own API.
set -eu
url=$2
key=$(docker exec "$3-shlink-1" printenv INITIAL_API_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Api-Key: $key" -H "Content-Type: application/json" "$url/rest/v3/$path" "$@"
}
visit() { curl -sS -m 30 -o /dev/null -w '%{redirect_url}' -A "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0" "$url/kept" "$@"; }
visits() { api short-urls/kept/visits | jq -re '.visits.data | length'; }
case $1 in
seed)
  api short-urls --data '{"longUrl": "https://example.com/kept", "customSlug": "kept", "title": "Kept link", "tags": ["kept"], "crawlable": false}' >/dev/null
  api short-urls/kept/redirect-rules --data '{"redirectRules": [{"longUrl": "https://example.com/kept-it", "conditions": [{"type": "language", "matchKey": null, "matchValue": "it"}]}]}' >/dev/null
  visit >/dev/null
  for _ in $(seq 30); do
    [ "$(visits)" = 0 ] || break
    sleep 1
  done
  ;;
verify)
  api short-urls/kept | jq -e '.title == "Kept link" and .tags == ["kept"]' >/dev/null || { echo "the link is gone" >&2; exit 1; }
  [ "$(visits)" -ge 1 ] || { echo "its visit is gone" >&2; exit 1; }
  [ "$(visit)" = https://example.com/kept ] || { echo "the link leads elsewhere" >&2; exit 1; }
  [ "$(visit -H "Accept-Language: it")" = https://example.com/kept-it ] || { echo "its rule is gone" >&2; exit 1; }
  ;;
esac
