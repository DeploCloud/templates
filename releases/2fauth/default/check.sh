#!/bin/sh
# An account with an encrypted two-factor secret in a group, and its own icon, through the app's own API.
set -eu
url=$2
secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Accept: application/json" -H "X-CSRF-TOKEN: ${csrf:-}" -H "X-Requested-With: XMLHttpRequest" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  web "api/v1/$path" -H "Content-Type: application/json" "$@"
}
touch "$work/jar"
csrf=$(web refresh-csrf)
case $1 in
seed)
  web user -d name=keeper -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d password_confirmation=Kept-by-Deplo-2026 >/dev/null
  csrf=$(web refresh-csrf)
  api settings/useEncryption -X PUT --data '{"value": true}' >/dev/null
  echo "$png" | base64 -d >"$work/kept.png"
  icon=$(web api/v1/icons -F "icon=@$work/kept.png;type=image/png" | jq -re .filename)
  group=$(api groups --data '{"name": "Kept group"}' | jq -re .id)
  api twofaccounts --data "{\"service\": \"Kept service\", \"account\": \"keeper\", \"icon\": \"$icon\", \"group_id\": $group, \"otp_type\": \"totp\", \"secret\": \"$secret\", \"digits\": 6, \"algorithm\": \"sha1\", \"period\": 30}" >/dev/null
  ;;
verify)
  web user/login -d email=keeper@example.com -d password=Kept-by-Deplo-2026 >/dev/null || { echo "cannot log in" >&2; exit 1; }
  csrf=$(web refresh-csrf)
  api settings/useEncryption | jq -e '.value == true' >/dev/null || { echo "the settings are gone" >&2; exit 1; }
  group=$(api groups | jq -re '.[] | select(.name == "Kept group") | .id') || { echo "the group is gone" >&2; exit 1; }
  account=$(api "twofaccounts?withSecret=1" | jq -ce --argjson group "$group" '.[] | select(.service == "Kept service" and .account == "keeper" and .group_id == $group)') || { echo "the account is gone" >&2; exit 1; }
  [ "$(echo "$account" | jq -r .secret)" = "$secret" ] || { echo "its secret is gone" >&2; exit 1; }
  [ "$(web "storage/icons/$(echo "$account" | jq -r .icon)" | base64 -w 0)" = "$png" ] || { echo "its icon is gone" >&2; exit 1; }
  ;;
esac
