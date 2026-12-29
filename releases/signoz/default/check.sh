#!/bin/sh
# The first account with a dashboard, and a log and a trace sent the way an application does, through the app's own API.
set -eu
url=$2
# The collector is a second service: like the domain, this sends /v1 to it.
collector=http://$(docker inspect "$3-otel-collector-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):4318
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() {
  org=$(api "v2/sessions/context?email=keeper@example.com&ref=https://app.example.com" | jq -re '.data.orgs[0].id') || { echo "the account is gone" >&2; exit 1; }
  token=$(api v2/sessions/email_password --data "{\"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026\", \"orgId\": \"$org\"}" | jq -re .data.accessToken) || { echo "cannot log in" >&2; exit 1; }
}
# The raw logs or traces of the last hour.
find() {
  now=$(date +%s)
  api v5/query_range --data "{\"schemaVersion\": \"v1\", \"start\": $(((now - 3600) * 1000)), \"end\": $(((now + 60) * 1000)), \"requestType\": \"raw\", \"compositeQuery\": {\"queries\": [
    {\"type\": \"builder_query\", \"spec\": {\"name\": \"A\", \"signal\": \"$1\", \"filter\": {\"expression\": \"$2\"}, \"limit\": 10}}]}}"
}
stored() { find logs "body CONTAINS 'Kept log'" | grep -q "Kept log" && find traces "name = 'Kept span'" | grep -q "Kept span"; }
case $1 in
seed)
  api v1/register --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "orgDisplayName": "Kept organization", "orgName": "kept"}' >/dev/null
  login
  api v2/dashboards --data '{"schemaVersion": "v6", "name": "kept-dashboard", "tags": [], "spec": {
    "display": {"name": "Kept dashboard", "description": "Kept text"}, "variables": [], "panels": {}, "layouts": [], "links": []}}' >/dev/null
  resource='"resource": {"attributes": [{"key": "service.name", "value": {"stringValue": "kept"}}]}'
  now=$(date +%s%N)
  for _ in $(seq 30); do
    curl -fsS -m 30 -o /dev/null -H "Content-Type: application/json" "$collector/v1/logs" --data "{\"resourceLogs\": [{$resource, \"scopeLogs\": [{\"logRecords\": [
      {\"timeUnixNano\": \"$now\", \"severityText\": \"INFO\", \"body\": {\"stringValue\": \"Kept log\"}}]}]}]}" && break
    sleep 2
  done
  curl -fsS -m 30 -o /dev/null -H "Content-Type: application/json" "$collector/v1/traces" --data "{\"resourceSpans\": [{$resource, \"scopeSpans\": [{\"spans\": [
    {\"traceId\": \"$(openssl rand -hex 16)\", \"spanId\": \"$(openssl rand -hex 8)\", \"name\": \"Kept span\", \"kind\": 1, \"startTimeUnixNano\": \"$now\", \"endTimeUnixNano\": \"$((now + 1000000))\"}]}]}]}"
  for _ in $(seq 30); do
    ! stored 2>/dev/null || exit 0
    sleep 2
  done
  echo "the log or the trace never arrives: $(find logs "body CONTAINS 'Kept'") $(find traces "name = 'Kept span'")" >&2
  exit 1
  ;;
verify)
  login
  api v2/dashboards | grep -q "Kept dashboard" || { echo "the dashboard is gone" >&2; exit 1; }
  stored || { echo "the log or the trace is gone" >&2; exit 1; }
  ;;
esac
