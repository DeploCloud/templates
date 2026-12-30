#!/bin/sh
# A playlist of the user's own, an account at a provider with its password, and a profile with a PIN.
set -eu
url=$2
token=$(docker exec "$3-iptvnator-1" printenv IPTVNATOR_ACCESS_TOKEN)
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/api/v1/sources")" = 401 ] || { echo "it lets in who has no token" >&2; exit 1; }
instance=$(curl -fsS -m 30 "$url/api/v1/instance" | jq -re .instanceId)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "X-IPTVnator-Instance-Id: $instance" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  api sources/kept-list -X PUT -H "If-None-Match: *" --data '{"id": "kept-list", "title": "Kept list", "kind": "m3u-text",
    "rawM3u": "#EXTM3U\n#EXTINF:-1 group-title=\"Kept group\",Kept channel\nhttps://example.com/kept.m3u8"}' >/dev/null
  api sources/kept-account -X PUT -H "If-None-Match: *" --data '{"id": "kept-account", "title": "Kept account", "kind": "xtream",
    "serverUrl": "https://example.com", "username": "keeper", "password": "kept-secret"}' >/dev/null
  api profiles --data '{"name": "Keeper", "pin": "2026"}' >/dev/null
  ;;
verify)
  api sources/kept-list | jq -e '.title == "Kept list" and (.rawM3u | contains("Kept channel"))' >/dev/null || { echo "the playlist is gone" >&2; exit 1; }
  api sources/kept-account | jq -e '.username == "keeper" and .password == "kept-secret"' >/dev/null || { echo "the account is gone" >&2; exit 1; }
  profile=$(api profiles | jq -re '.profiles[] | select(.name == "Keeper") | .id') || { echo "the profile is gone" >&2; exit 1; }
  ! api "profiles/$profile/unlock" --data '{"pin": "0000"}' >/dev/null 2>&1 || { echo "any PIN opens the profile" >&2; exit 1; }
  api "profiles/$profile/unlock" --data '{"pin": "2026"}' | jq -e .unlocked >/dev/null || { echo "its PIN no longer works" >&2; exit 1; }
  ;;
esac
