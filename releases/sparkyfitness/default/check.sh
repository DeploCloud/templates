#!/bin/sh
# An account with a weight, a progress photo and a provider's key, which the app encrypts, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
echo "$png" | base64 -d >"$work/kept.png"
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$work/jar" -c "$work/jar" -H "Origin: https://app.example.com" "$url/api/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
[ "$1" = verify ] || json auth/sign-up/email --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
json auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  json measurements/check-in --data '{"entry_date": "2026-01-02", "weight": 71.5}' >/dev/null
  api measurements/check-in-photos/2026-01-02/front -F "photo=@$work/kept.png;type=image/png" >/dev/null
  json external-providers/ --data '{"provider_name": "Kept provider", "provider_type": "usda", "app_key": "Kept-by-Deplo-2026", "is_active": false}' >/dev/null
  ;;
verify)
  json measurements/check-in/2026-01-02 | jq -e '(.weight | tonumber) == 71.5' >/dev/null || { echo "the weight is gone" >&2; exit 1; }
  photo=$(json measurements/check-in-photos/ | jq -re '.[0].id') || { echo "the photo is gone" >&2; exit 1; }
  api "measurements/check-in-photos/file/$photo" | cmp -s - "$work/kept.png" || { echo "the photo's file is gone" >&2; exit 1; }
  provider=$(json external-providers/ | jq -re '.[] | select(.provider_name == "Kept provider") | .id') || { echo "the provider is gone" >&2; exit 1; }
  json "external-providers/$provider" | jq -e '.app_key == "Kept-by-Deplo-2026"' >/dev/null || { echo "the provider's key is gone" >&2; exit 1; }
  ;;
esac
