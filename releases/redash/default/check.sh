#!/bin/sh
# An account, a data source with its password, a query with its result and a dashboard, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Key ${key:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() {
  web() { curl -fsS -m 60 -b "$jar" -c "$jar" "$@"; }
  web -o /dev/null "$url/login"
  web -o /dev/null "$url/login" -d email=keeper@example.com -d password=Kept-by-Deplo-2026 \
    --data-urlencode "csrf_token=$(awk '$6 == "csrf_token" {print $7}' "$jar")"
  key=$(web "$url/api/users/$(web "$url/api/session" | jq -re .user.id)" | jq -re .api_key) || { echo "cannot log in" >&2; exit 1; }
}
# The rows of a new run, which needs the password of the data source.
run() {
  job=$(jq -n --argjson id "$1" '{data_source_id: $id, query: "select '"'Kept row'"' as kept", max_age: 0}' | api query_results --data @- | jq -re .job.id)
  for _ in $(seq 60); do
    answer=$(api "jobs/$job")
    case $(echo "$answer" | jq .job.status) in
    3) api "query_results/$(echo "$answer" | jq -re .job.query_result_id)" | jq -re '.query_result.data.rows[0].kept'; return ;;
    4) echo "$answer" >&2; return 1 ;;
    esac
    sleep 1
  done
  echo "the query does not end: $answer" >&2
  return 1
}
case $1 in
seed)
  # The setup page would also send the address to the makers of the app.
  docker exec "$3-redash-1" /app/manage.py users create_root keeper@example.com Keeper --password Kept-by-Deplo-2026 >/dev/null
  login
  source=$(docker exec "$3-redash-db-1" printenv POSTGRES_PASSWORD |
    jq -R '{name: "Kept source", type: "pg", options: {host: "redash-db", port: 5432, user: "redash", password: ., dbname: "redash"}}' | api data_sources --data @- | jq -re .id)
  run "$source" >/dev/null
  api queries --data "{\"data_source_id\": $source, \"name\": \"Kept query\", \"description\": \"Kept text\", \"query\": \"select 'Kept row' as kept\", \"schedule\": null, \"options\": {\"parameters\": []}}" >/dev/null
  dashboard=$(api dashboards --data '{"name": "Kept dashboard"}' | jq -re .id)
  api widgets --data "{\"dashboard_id\": $dashboard, \"visualization_id\": null, \"text\": \"Kept words\", \"width\": 1, \"options\": {}}" >/dev/null
  ;;
verify)
  login
  query=$(api queries | jq -re '.results[] | select(.name == "Kept query" and .description == "Kept text") | .id') || { echo "the query is gone" >&2; exit 1; }
  api "queries/$query/results" --data '{"max_age": -1}' | jq -e '.query_result.data.rows[0].kept == "Kept row"' >/dev/null || { echo "its result is gone" >&2; exit 1; }
  dashboard=$(api dashboards | jq -re '.results[] | select(.name == "Kept dashboard") | .id') || { echo "the dashboard is gone" >&2; exit 1; }
  api "dashboards/$dashboard" | jq -e 'any(.widgets[]; .text == "Kept words")' >/dev/null || { echo "the dashboard lost its text" >&2; exit 1; }
  source=$(api data_sources | jq -re '.[] | select(.name == "Kept source") | .id') || { echo "the data source is gone" >&2; exit 1; }
  [ "$(run "$source")" = "Kept row" ] || { echo "the data source lost its password" >&2; exit 1; }
  ;;
esac
