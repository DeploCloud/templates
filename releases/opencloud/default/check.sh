#!/bin/sh
# A shared space and a file that holds an app token, through the app's own API. The tokens come from the app's own
# command: signing in to the web app needs the real domain.
set -eu
url=$2
password=$(docker exec "$3-opencloud-1" printenv IDM_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$token" "$url/$path" "$@"
}
new_token() { docker exec "$3-opencloud-1" opencloud auth-app create --user-name=admin --expiration=72h | sed -n 's/^ *token: *//p'; }
for _ in $(seq 30); do
  token=$(new_token "$@" 2>/dev/null) && [ -n "$token" ] && api graph/v1.0/me >/dev/null 2>&1 && break
  sleep 2
done
curl -fsS -m 30 "$url/signin/v1/identifier/_/logon" -H "Host: app.example.com" -H "Kopano-Konnect-XSRF: 1" -H "Origin: https://app.example.com" \
  -H "Referer: https://app.example.com/signin/v1/identifier" -H "Content-Type: application/json" --data "{\"state\": \"kept\", \"params\": [\"admin\", \"$password\", \"1\"]}" |
  jq -e .success >/dev/null || { echo "the admin password is refused" >&2; exit 1; }
case $1 in
seed)
  api graph/v1.0/drives -H "Content-Type: application/json" --data '{"name": "Kept space"}' >/dev/null
  space=$(api graph/v1.0/me/drives | jq -re '.value[] | select(.name == "Kept space") | .id')
  api "dav/spaces/$space/kept.txt" -X PUT -H "Content-Type: text/plain" --data "$token"
  ;;
verify)
  space=$(api graph/v1.0/me/drives | jq -re '.value[] | select(.name == "Kept space") | .id') || { echo "the space is gone" >&2; exit 1; }
  token=$(api "dav/spaces/$space/kept.txt") || { echo "the file is gone" >&2; exit 1; }
  api graph/v1.0/me | jq -e '.onPremisesSamAccountName == "admin"' >/dev/null || { echo "the app token is gone" >&2; exit 1; }
  ;;
esac
