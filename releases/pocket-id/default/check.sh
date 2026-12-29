#!/bin/sh
# The first administrator, a setting, and an app with its logo and secret. The app's notes hold the ID of the key that
# signs every login: with another key each connected app would refuse them.
set -eu
url=$2
jar=$(mktemp)
logo=$(mktemp)
trap 'rm -f "$jar" "$logo"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$logo"
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
key() { curl -fsS -m 30 "$url/.well-known/jwks.json" | jq -re '[.keys[].kid] | sort | join(" ")'; }
answer() { curl -sS -m 30 -o /dev/null -w '%{http_code}' -u "kept:$1" "$url/api/oidc/introspect" -d token=none; }
case $1 in
seed)
  json signup/setup --data '{"username": "keeper", "email": "keeper@example.com", "firstName": "Kept", "lastName": "Keeper"}' >/dev/null
  json admin/clients --data "{\"id\": \"kept\", \"name\": \"Kept app\", \"notes\": \"$(key)\", \"callbackURLs\": [\"https://kept.example.com/callback\"]}" >/dev/null
  json admin/clients/kept/secrets --data '{"secret": "Kept-by-Deplo-2026"}' >/dev/null
  api admin/clients/kept/logo -F "file=@$logo;filename=kept.png;type=image/png"
  json admin/application-configuration -X PATCH --data '{"appName": "Kept logins"}' >/dev/null
  ;;
verify)
  code=$(docker exec "$3-pocket-id-1" /app/pocket-id one-time-access-token keeper | sed -n 's|.*/lc/||p') && [ -n "$code" ] || { echo "the administrator is gone" >&2; exit 1; }
  json one-time-access-token --data "{\"token\": \"$code\"}" | jq -e '.username == "keeper" and .isAdmin' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  client=$(api admin/clients/kept) || { echo "the app is gone" >&2; exit 1; }
  echo "$client" | jq -e '.callbackURLs == ["https://kept.example.com/callback"]' >/dev/null || { echo "the app lost its address" >&2; exit 1; }
  [ "$(echo "$client" | jq -r .notes)" = "$(key)" ] || { echo "it signs with another key now" >&2; exit 1; }
  [ "$(answer Kept-by-Deplo-2026)" = 200 ] || { echo "the app's secret is refused" >&2; exit 1; }
  [ "$(answer another-secret-2026)" = 401 ] || { echo "any secret is accepted" >&2; exit 1; }
  api clients/kept/logo | cmp -s - "$logo" || { echo "the logo is gone" >&2; exit 1; }
  api application-configuration | jq -e '.[] | select(.key == "appName" and .value == "Kept logins")' >/dev/null || { echo "the setting is gone" >&2; exit 1; }
  ;;
esac
