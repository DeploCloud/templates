#!/bin/sh
# A data source with its password, a dataset, a chart and a dashboard, through the app's own API.
set -eu
db=$(docker exec "$3-apache-superset-db-1" printenv POSTGRES_PASSWORD)
password=$(docker exec "$3-apache-superset-init-1" printenv ADMIN_PASSWORD 2>/dev/null || docker exec "$3-apache-superset-1" printenv ADMIN_PASSWORD)
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Authorization: Bearer ${token:-}" -H "X-CSRFToken: ${csrf:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
named() {
  api "$1/" -G --data-urlencode "q=(filters:!((col:$2,opr:eq,value:'$3')))" | jq -re '.result[0].id'
}
token=$(api security/login --data "{\"username\": \"admin\", \"password\": \"$password\", \"provider\": \"db\"}" | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
csrf=$(api security/csrf_token/ | jq -re .result)
case $1 in
seed)
  source=$(api database/ --data "{\"database_name\": \"Kept source\", \"expose_in_sqllab\": true, \"sqlalchemy_uri\": \"postgresql://superset:$db@apache-superset-db:5432/superset\"}" | jq -re .id)
  data=$(api dataset/ --data "{\"database\": $source, \"schema\": \"public\", \"table_name\": \"kept_data\", \"sql\": \"SELECT 'Kept row' AS kept\"}" | jq -re .id)
  board=$(api dashboard/ --data '{"dashboard_title": "Kept dashboard", "slug": "kept"}' | jq -re .id)
  api chart/ --data "{\"slice_name\": \"Kept chart\", \"viz_type\": \"table\", \"datasource_id\": $data, \"datasource_type\": \"table\", \"params\": \"{}\", \"dashboards\": [$board]}" >/dev/null
  ;;
verify)
  board=$(named dashboard dashboard_title "Kept dashboard") || { echo "the dashboard is gone" >&2; exit 1; }
  api "dashboard/$board/charts" | jq -e '.result[] | select(.slice_name == "Kept chart")' >/dev/null || { echo "its chart is gone" >&2; exit 1; }
  data=$(named dataset table_name kept_data) || { echo "the dataset is gone" >&2; exit 1; }
  # Only the stored password opens the source.
  api chart/data --data "{\"datasource\": {\"id\": $data, \"type\": \"table\"}, \"force\": true, \"queries\": [{\"columns\": [\"kept\"], \"row_limit\": 1}]}" |
    jq -e '.result[0].data[0].kept == "Kept row"' >/dev/null || { echo "the data source does not answer" >&2; exit 1; }
  ;;
esac
