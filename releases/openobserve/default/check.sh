#!/bin/sh
# An account, a log line, a function and a dashboard, through the app's own API.
set -eu
url=$2
# The image has no shell to ask.
root=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$3-openobserve-1")
root=$(echo "$root" | sed -n 's/^ZO_ROOT_USER_EMAIL=//p'):$(echo "$root" | sed -n 's/^ZO_ROOT_USER_PASSWORD=//p')
keeper=keeper@example.com:Kept-by-Deplo-2026
api() {
  user=$1
  path=$2
  shift 2
  curl -fsS -m 30 -u "$user" -H "Content-Type: application/json" "$url/api/default/$path" "$@"
}
logs() {
  now=$(date +%s)
  api "$keeper" _search --data "{\"query\": {\"sql\": \"SELECT * FROM kept\", \"start_time\": $((now - 86400))000000, \"end_time\": $((now + 60))000000, \"from\": 0, \"size\": 10}}" |
    jq -e 'any(.hits[]; .message == "Kept line" and .level == "info")' >/dev/null
}
case $1 in
seed)
  api "$root" users --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "first_name": "Keeper", "last_name": "Kept", "role": "admin"}' >/dev/null
  api "$keeper" kept/_json --data '[{"level": "info", "message": "Kept line"}]' >/dev/null
  api "$keeper" functions --data '{"name": "kept", "function": ".kept = true\n.", "params": "row", "transType": 0}' >/dev/null
  api "$keeper" dashboards --data '{"version": 5, "title": "Kept dashboard", "description": "Kept text", "tabs": [{"tabId": "default", "name": "Default", "panels": []}]}' >/dev/null
  for _ in $(seq 30); do
    ! logs 2>/dev/null || break
    sleep 1
  done
  ;;
verify)
  api "$keeper" functions | jq -e 'any(.list[]; .name == "kept" and (.function | contains(".kept = true")))' >/dev/null || { echo "the function is gone" >&2; exit 1; }
  api "$keeper" dashboards | jq -e 'any(.dashboards[]; tostring | contains("Kept dashboard"))' >/dev/null || { echo "the dashboard is gone" >&2; exit 1; }
  logs || { echo "the log line is gone" >&2; exit 1; }
  ;;
esac
