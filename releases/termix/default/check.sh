#!/bin/sh
# The first account, a stored password and a server that uses it, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
account='{"username": "keeper", "password": "Kept-by-Deplo-2026"}'
login() { api users/login --data "$account" >/dev/null || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  api users/create --data "$account" >/dev/null
  login
  id=$(api credentials --data '{"name": "Kept credential", "authType": "password", "username": "root", "password": "kept-secret"}' | jq -re .id)
  api host/db/host --data "{\"name\": \"Kept server\", \"ip\": \"192.0.2.10\", \"port\": 22, \"username\": \"root\", \"authType\": \"credential\",
    \"credentialId\": $id, \"folder\": \"Kept folder\", \"notes\": \"Kept text\", \"statusCheckEnabled\": false}" >/dev/null
  ;;
verify)
  login
  id=$(api host/db/host | jq -re '.[] | select(.name == "Kept server" and .ip == "192.0.2.10" and .folder == "Kept folder" and .notes == "Kept text") | .credentialId') ||
    { echo "the server is gone" >&2; exit 1; }
  api "credentials/$id" | jq -e '.name == "Kept credential" and .password == "kept-secret"' >/dev/null || { echo "its password is gone" >&2; exit 1; }
  ;;
esac
