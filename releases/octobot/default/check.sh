#!/bin/sh
# A profile copied and described by the owner and a currency to trade.
set -eu
url=$2
password=$(docker exec "$3-octobot-auth-1" printenv ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -u "admin:$password" -H "Host: app.example.com" "$url/$path" "$@"
}
# profile <name>: the id of a profile, by the name the page shows.
profile() { web profile | grep -oE 'data-role="profile-name" data-profile-id="[^"]*">[^<]*' | grep -F ">$1" | head -n 1 | sed 's/.*data-profile-id="\([^"]*\)".*/\1/'; }
for _ in $(seq 60); do
  web profile -o /dev/null 2>/dev/null && break
  sleep 3
done
case $1 in
seed)
  web 'accept_terms?accept_terms=True' -o /dev/null
  web 'profiles_management/duplicate?profile_id=default' -o /dev/null
  id=$(profile 'Non-Trading_(copy)')
  [ -n "$id" ] || { echo "the profile is not copied: $(web profile | grep -oE 'data-profile-id="[^"]*">[^<]*' | tr '\n' ' ')" >&2; exit 1; }
  web profiles_management/update -o /dev/null -H 'Content-Type: application/json' -d "{\"id\": \"$id\", \"name\": \"Kept profile\", \"description\": \"Kept description\", \"risk\": 3}"
  web api/set_config_currency -o /dev/null -H 'Content-Type: application/json' -d '{"action": "update", "currencies": {"Litecoin": {"enabled": true, "pairs": ["LTC/USDT"]}}}'
  ;;
verify)
  code=$(curl -s -m 60 -o /dev/null -w '%{http_code}' -H "Host: app.example.com" "$url/")
  [ "$code" = 401 ] || { echo "it answers without the password: $code" >&2; exit 1; }
  id=$(profile 'Kept profile')
  [ -n "$id" ] || { echo "the profile is gone" >&2; exit 1; }
  web "profiles_management/export?profile_id=$id" >"$work/profile.zip"
  python3 -c 'import json, sys, zipfile; p = json.load(zipfile.ZipFile(sys.argv[1]).open("profile.json"))["profile"]; assert p["description"] == "Kept description" and p["risk"] == 3' "$work/profile.zip" ||
    { echo "the profile lost its description" >&2; exit 1; }
  web api/get_config_currency | jq -e '.Litecoin.pairs == ["LTC/USDT"]' >/dev/null || { echo "the currency is gone" >&2; exit 1; }
  ;;
esac
