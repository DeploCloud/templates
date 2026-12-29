#!/bin/sh
# An account's credentials file and a client key, through the API of the app's own panel.
set -eu
password=$(docker exec "$3-cliproxyapi-1" printenv MANAGEMENT_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $password" -H "Content-Type: application/json" "$url/v0/management/$path" "$@"
}
case $1 in
seed)
  api "auth-files?name=kept.json" --data '{"type": "codex", "email": "keeper@example.com", "access_token": "kept", "disabled": true}' >/dev/null
  api api-keys -X PATCH --data '{"old": "", "new": "Kept-by-Deplo-2026"}' >/dev/null
  ;;
verify)
  api "auth-files/download?name=kept.json" | jq -e '.email == "keeper@example.com" and .access_token == "kept"' >/dev/null || { echo "the credentials file is gone" >&2; exit 1; }
  curl -fsS -m 30 -o /dev/null -H "Authorization: Bearer Kept-by-Deplo-2026" "$url/v1/models" || { echo "the client key is gone" >&2; exit 1; }
  ;;
esac
