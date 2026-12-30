#!/bin/sh
# The first setup, then a page that holds an API token the server has to know, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
# Right after the setup the app switches over by itself, so the first tries can fail.
login() {
  for _ in $(seq 10); do
    answer=$(api .dashboard/api/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}') || answer=
    case $answer in *'"ok"'*) return ;; esac
    sleep 1
  done
  echo "cannot log in: $answer" >&2
  exit 1
}
case $1 in
seed)
  api .setup/api/complete --data '{"adminUsername": "keeper", "adminPassword": "Kept-by-Deplo-2026", "space": {"name": "Kept space", "prefix": "/"}}' >/dev/null
  login
  token=$(api .dashboard/api/admin/users/keeper/tokens --data '{"name": "Kept token"}' | jq -re .token)
  api .fs/Kept.md -X PUT -H "Content-Type: text/markdown" -H "X-Sync-Mode: true" --data "Kept text $token" >/dev/null
  ;;
verify)
  login
  token=$(api .fs/Kept.md -H "X-Sync-Mode: true" | sed -n 's/^Kept text //p')
  [ -n "$token" ] || { echo "the page is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "X-Sync-Mode: true" "$url/.fs" | jq -e '.[] | select(.name == "Kept.md")' >/dev/null ||
    { echo "the API token is gone" >&2; exit 1; }
  ;;
esac
