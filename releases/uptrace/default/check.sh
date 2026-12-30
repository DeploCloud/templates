#!/bin/sh
# The admin's own name and password, a renamed project, a dashboard, a monitor, an access key and a trace a service sent, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
var() { docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$container" | sed -n "s/^$1=//p"; }
container=$3-uptrace-1
email=$(var UPTRACE_ADMIN_EMAIL)
first=$(var UPTRACE_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "Content-Type: application/json" "$url/internal/v1/$path" "$@"
}
login() { api users/login -o /dev/null --data "{\"email\": \"$email\", \"password\": \"$1\"}"; }
trace=5b8efff798038103d269b633813fc60c
shown() { api "traces/1/$trace" 2>/dev/null | jq -e 'any(.spans[]; .name == "Kept span")' >/dev/null; }
case $1 in
seed)
  login "$first"
  api users/current | jq '.user | {name: "Keeper", phone, emailsMutedUntil, timeZone}' | api users/current -X PUT -o /dev/null --data @-
  api projects/1 -X PUT -o /dev/null --data '{"name": "Kept project"}'
  api dashboards/1 -o "$work/answer" --data '{"name": "Kept dashboard", "tags": [], "minInterval": 0, "timeOffset": 0, "tooltipsConnected": false, "defaultTimePeriod": 0, "variables": []}' || { echo "the dashboard is not made: $(cat "$work/answer")" >&2; exit 1; }
  api monitors/1/threshold -o "$work/answer" --data '{"name": "Kept monitor", "notifyEveryoneByEmail": false,
    "params": {"metrics": [{"name": "uptrace_tracing_spans", "alias": "$spans"}], "query": "histogram_count($spans) as spans | group by host_name", "column": {"name": "spans", "unit": "1"}, "maxValue": 1000}}' || { echo "the monitor is not made: $(cat "$work/answer")" >&2; exit 1; }
  key=$(api projects/1/tokens --data '{"name": "Kept key"}' | jq -re .token.token)
  now=$(date +%s)
  curl -fsS -m 30 -o /dev/null "$url/v1/traces" -H "Content-Type: application/json" -H "uptrace-dsn: https://$key@app.example.com" --data "{\"resourceSpans\": [{\"resource\": {\"attributes\": [{\"key\": \"service.name\", \"value\": {\"stringValue\": \"kept-service\"}}]},
    \"scopeSpans\": [{\"spans\": [{\"traceId\": \"$trace\", \"spanId\": \"eee19b7ec3c1b174\", \"name\": \"Kept span\", \"kind\": 2, \"startTimeUnixNano\": \"${now}000000000\", \"endTimeUnixNano\": \"${now}500000000\"}]}]}]}"
  for _ in $(seq 30); do
    ! shown || break
    sleep 2
  done
  shown || { echo "the trace does not show" >&2; exit 1; }
  api users/password -X PUT -o /dev/null --data "{\"oldPassword\": \"$first\", \"password\": \"Kept-by-Deplo-2026\"}"
  ;;
verify)
  login Kept-by-Deplo-2026 || { echo "cannot log in with the new password" >&2; exit 1; }
  ! login "$first" 2>/dev/null || { echo "the first password works again" >&2; exit 1; }
  login Kept-by-Deplo-2026
  [ "$(api users/current | jq -r .user.name)" = Keeper ] || { echo "the admin lost their name" >&2; exit 1; }
  [ "$(api projects/1 | jq -r .project.name)" = "Kept project" ] || { echo "the project lost its name" >&2; exit 1; }
  api dashboards/1 | jq -e 'any(.dashboards[]; .name == "Kept dashboard")' >/dev/null || { echo "the dashboard is gone" >&2; exit 1; }
  api monitors/1 | jq -e 'any(.monitors[]; .name == "Kept monitor" and .params.maxValue == 1000 and (.params.query | contains("$spans")))' >/dev/null || { echo "the monitor is gone: $(api monitors/1 | cut -c1-600)" >&2; exit 1; }
  api projects/1/tokens | jq -e 'any(.tokens[]; .name == "Kept key")' >/dev/null || { echo "the access key is gone" >&2; exit 1; }
  shown || { echo "the trace is gone" >&2; exit 1; }
  ;;
esac
