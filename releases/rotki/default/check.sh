#!/bin/sh
# An account with a note and the key of a blockchain service, through the app's own API. Its password unlocks its database.
set -eu
url=$2
password=$(docker exec "$3-rotki-auth-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 120 -b "$jar" -c "$jar" -u "admin:$password" -H "Content-Type: application/json" "$url/api/1/$path" "$@"
}
logout() { api users/keeper -X PATCH --data '{"action": "logout"}' >/dev/null; }
case $1 in
seed)
  api users -X PUT --data '{"name": "keeper", "password": "Kept-by-Deplo-2026", "initial_settings": {"submit_usage_analytics": false}}' >/dev/null
  api notes -X PUT --data '{"title": "Kept note", "content": "Kept text", "location": "", "is_pinned": true}' >/dev/null
  api external_services -X PUT --data '{"services": [{"name": "etherscan", "api_key": "kept-secret"}]}' >/dev/null
  logout
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/api/1/users")" = 401 ] || { echo "it does not ask for the password" >&2; exit 1; }
  # The first call opens the session, the second one the account.
  api users/keeper/authenticate --data '{"password": "Kept-by-Deplo-2026"}' >/dev/null && api users/keeper --data '{"password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  notes=$(api notes --data '{}')
  key=$(api external_services -X GET --data '{}' | jq -r .result.etherscan.api_key)
  logout
  echo "$notes" | jq -e 'any(.result.entries[]; .title == "Kept note" and .content == "Kept text")' >/dev/null || { echo "the note is gone" >&2; exit 1; }
  [ "$key" = kept-secret ] || { echo "the key of the service is gone" >&2; exit 1; }
  ;;
esac
