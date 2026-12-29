#!/bin/sh
# An account, a machine with an alert and a point of its history, through the app's own API. The machine's name holds
# the hub's own key: with another one no agent would answer it any more.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() { api "collections/$1/auth-with-password" --data '{"identity": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'; }
records() { api "collections/$1/records" | jq -e --arg key "${key:-}" --arg id "${id:-}" "$2"; }
case $1 in
seed)
  api beszel/create-user --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  me=$(login users)
  token=$(echo "$me" | jq -re .token)
  user=$(echo "$me" | jq -re .record.id)
  key=$(api beszel/info | jq -re .key)
  id=$(api collections/systems/records --data "{\"name\": \"Kept by $key\", \"host\": \"192.0.2.10\", \"port\": \"45876\", \"users\": [\"$user\"]}" | jq -re .id)
  api beszel/user-alerts --data "{\"name\": \"CPU\", \"value\": 86, \"min\": 7, \"systems\": [\"$id\"]}" >/dev/null
  # Only an agent, or the owner of the database, adds to the history.
  token=$(login _superusers | jq -re .token)
  api collections/system_stats/records --data "{\"system\": \"$id\", \"type\": \"480m\", \"stats\": {\"cpu\": 26.12}}" >/dev/null
  ;;
verify)
  token=$(login users | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
  key=$(api beszel/info | jq -re .key)
  id=$(records systems '.items[] | select(.host == "192.0.2.10") | .id' | jq -r .) && [ -n "$id" ] || { echo "the machine is gone" >&2; exit 1; }
  records systems 'any(.items[]; .name == "Kept by \($key)")' >/dev/null || { echo "the hub has another key" >&2; exit 1; }
  records alerts 'any(.items[]; .system == $id and .name == "CPU" and .value == 86 and .min == 7)' >/dev/null || { echo "the alert is gone" >&2; exit 1; }
  records system_stats 'any(.items[]; .system == $id and .stats.cpu == 26.12)' >/dev/null || { echo "its history is gone" >&2; exit 1; }
  ;;
esac
