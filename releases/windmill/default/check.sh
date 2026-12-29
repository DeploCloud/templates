#!/bin/sh
# A workspace with a script, its schedule, a secret and the result and logs of a run, through the app's own API.
set -eu
url=$2
password=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$3-windmill-init-1" | sed -n 's/^ADMIN_PASSWORD=//p')
api() {
  path=$1
  shift
  curl -fsS -m 90 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
token=$(api auth/login --data "{\"email\": \"admin@windmill.dev\", \"password\": \"$password\"}") || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api workspaces/create --data '{"id": "kept", "name": "Kept workspace"}' >/dev/null
  api w/kept/folders/create --data '{"name": "kept"}' >/dev/null
  api w/kept/variables/create --data '{"path": "f/kept/secret", "value": "Kept-by-Deplo-2026", "is_secret": true, "description": "Kept secret"}' >/dev/null
  api w/kept/scripts/create --data '{"path": "f/kept/script", "summary": "Kept script", "description": "", "language": "bash", "content": "echo \"Kept log\"\necho \"Kept result\""}' >/dev/null
  api w/kept/schedules/create --data '{"path": "f/kept/schedule", "schedule": "0 0 12 1 1 *", "timezone": "Etc/UTC", "script_path": "f/kept/script", "is_flow": false, "args": {}, "enabled": true}' >/dev/null
  for _ in $(seq 20); do
    result=$(api w/kept/jobs/run_wait_result/p/f/kept/script --data '{}' 2>/dev/null) && break
    sleep 3
  done
  echo "$result" | grep -q "Kept result" || { echo "the script does not run: $result" >&2; exit 1; }
  ;;
verify)
  api w/kept/scripts/get/p/f/kept/script | jq -e '.summary == "Kept script" and (.content | contains("Kept log"))' >/dev/null || { echo "the script is gone" >&2; exit 1; }
  api w/kept/schedules/get/f/kept/schedule | jq -e '.enabled and .schedule == "0 0 12 1 1 *"' >/dev/null || { echo "the schedule is gone" >&2; exit 1; }
  api w/kept/variables/get_value/f/kept/secret | jq -e '. == "Kept-by-Deplo-2026"' >/dev/null || { echo "the secret lost its value" >&2; exit 1; }
  job=$(api "w/kept/jobs/completed/list?script_path_exact=f/kept/script&success=true" | jq -re '.[0].id') || { echo "the run is gone" >&2; exit 1; }
  api "w/kept/jobs_u/completed/get_result/$job" | grep -q "Kept result" || { echo "the run lost its result" >&2; exit 1; }
  api "w/kept/jobs_u/get_logs/$job" | grep -q "Kept log" || { echo "the run lost its logs" >&2; exit 1; }
  ;;
esac
