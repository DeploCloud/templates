#!/bin/sh
# A log sent to the collector with the team's key, a saved search and a dashboard, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Forwarded-Proto: https" -H "Cookie: $(cat "$jar")" "$url/api/$path" "$@"
}
login() {
  curl -sS -m 60 -o /dev/null -D - -H "X-Forwarded-Proto: https" -H "Content-Type: application/json" "$url/api/login/password" \
    --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | grep -io 'connect.sid=[^;]*' >"$jar"
}
logs() {
  connection=$(api connections | jq -re '.[0].id')
  api clickhouse-proxy -H "x-hyperdx-connection-id: $connection" -H "Content-Type: text/plain" --data "SELECT Body FROM default.otel_logs WHERE ServiceName = 'kept'"
}
for _ in $(seq 60); do
  api installation >/dev/null 2>&1 && ready=1 && break
  sleep 2
done
[ -n "${ready:-}" ] || { echo "the API does not answer" >&2; exit 1; }
case $1 in
seed)
  api register/password -H "Content-Type: application/json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "confirmPassword": "Kept-by-Deplo-2026"}' >/dev/null
  login
  source=$(api sources | jq -re '.[] | select(.kind == "log") | .id')
  api saved-search -H "Content-Type: application/json" --data "{\"name\": \"Kept search\", \"select\": \"Body\", \"where\": \"kept\", \"whereLanguage\": \"lucene\", \"source\": \"$source\", \"tags\": [\"kept\"]}" >/dev/null
  api dashboards -H "Content-Type: application/json" --data '{"name": "Kept dashboard", "tiles": [], "tags": ["kept"]}' >/dev/null
  key=$(api team | jq -re .apiKey)
  collector=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-clickstack-otel-collector-1")
  # The collector learns the key from the app some time after the team is made, and starts again with it.
  for _ in $(seq 40); do
    curl -fsS -m 10 -H "Authorization: $key" -H "Content-Type: application/json" "http://$collector:4318/v1/logs" --data "{\"resourceLogs\": [{\"resource\": {\"attributes\": [{\"key\": \"service.name\", \"value\": {\"stringValue\": \"kept\"}}]},
      \"scopeLogs\": [{\"logRecords\": [{\"timeUnixNano\": \"$(date +%s)000000000\", \"severityText\": \"INFO\", \"body\": {\"stringValue\": \"Kept log\"}}]}]}]}" >/dev/null 2>&1 || true
    sleep 3
    logs 2>/dev/null | grep -q "Kept log" && exit
  done
  echo "the log never arrives: $(logs 2>&1)" >&2
  exit 1
  ;;
verify)
  login || { echo "cannot log in" >&2; exit 1; }
  api saved-search | jq -e 'any(.[]; .name == "Kept search" and .where == "kept")' >/dev/null || { echo "the saved search is gone" >&2; exit 1; }
  api dashboards | jq -e 'any(.[]; .name == "Kept dashboard")' >/dev/null || { echo "the dashboard is gone" >&2; exit 1; }
  logs | grep -q "Kept log" || { echo "the log is gone" >&2; exit 1; }
  ;;
esac
