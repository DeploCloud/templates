#!/bin/sh
# The first setup, a watched server with a report it sent, a ping task and an uploaded icon, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() {
  for _ in $(seq 30); do
    api login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null 2>&1 && return
    sleep 1
  done
  echo "cannot log in" >&2
  exit 1
}
picture() {
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d
}
case $1 in
seed)
  api install/complete --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "sitename": "Kept site", "description": "Kept text", "metric_dsn": "./data/metrics.db"}' >/dev/null
  login
  added=$(api admin/client/add --data '{"name": "Kept server"}')
  server=$(echo "$added" | jq -re .uuid)
  # What the agent on a watched server sends, without the login: with it the app sees a user and refuses.
  curl -fsS -m 30 -H "Content-Type: application/json" "$url/api/clients/v2/rpc?token=$(echo "$added" | jq -re .token)" --data '{"jsonrpc": "2.0", "id": 1, "method": "agent.report",
    "params": {"report": {"cpu": {"usage": 42}, "ram": {"total": 2000, "used": 1000}, "disk": {"total": 2000, "used": 1000}, "uptime": 60, "process": 7}}}' >/dev/null
  api admin/ping/add --data "{\"name\": \"Kept ping\", \"target\": \"example.com\", \"type\": \"tcp\", \"interval\": 60, \"clients\": [\"$server\"]}" >/dev/null
  picture | curl -fsS -m 30 -b "$jar" -X PUT --data-binary @- "$url/api/admin/update/favicon" >/dev/null
  ;;
verify)
  login
  api public | jq -e '.data.sitename == "Kept site"' >/dev/null || { echo "the settings are gone" >&2; exit 1; }
  server=$(api admin/client/list | jq -re '.[] | select(.name == "Kept server") | .uuid') || { echo "the server is gone" >&2; exit 1; }
  api admin/ping/ | jq -e --arg server "$server" 'any(.data[]; .name == "Kept ping" and .clients == [$server])' >/dev/null || { echo "the ping task is gone" >&2; exit 1; }
  for _ in $(seq 30); do
    history=$(api "records/load?uuid=$server&hours=4&load_type=cpu")
    ! echo "$history" | jq -e 'any(.data.records[]; .cpu == 42)' >/dev/null || break
    sleep 2
  done
  echo "$history" | jq -e 'any(.data.records[]; .cpu == 42)' >/dev/null || { echo "the server's history is gone: $history" >&2; exit 1; }
  curl -fsS -m 30 "$url/favicon.ico" -o "$jar"
  picture | cmp -s - "$jar" || { echo "the icon is gone" >&2; exit 1; }
  ;;
esac
