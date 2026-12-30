#!/bin/sh
# The first setup, a database with a table and a row typed in it, and an uploaded file imported again later, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
web() {
  path=$1
  shift
  curl -fsS -m 90 -b "$work/jar" -c "$work/jar" -H "X-CSRFToken: $(awk '$6 == "csrftoken" {print $7}' "$work/jar")" "$url/$path" "$@"
}
rpc() {
  answer=$(jq -nc --arg method "$1" --argjson params "$2" '{jsonrpc: "2.0", id: 1, $method, $params}' | web api/rpc/v0/ -H "Content-Type: application/json" --data @-)
  echo "$answer" | jq -ce 'select(has("result")) | .result' || { echo "$1 fails: $answer" >&2; return 1; }
}
rows() { rpc records.list "{\"database_id\": $1, \"table_oid\": $2}"; }
case $1 in
seed)
  web complete_installation/ -o /dev/null
  web complete_installation/ -o "$work/answer" -d username=keeper -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026
  database=$(rpc databases.setup.create_new '{"database": "kept", "nickname": "Kept database"}' | jq -re .database.id) || { cat "$work/answer" >&2; exit 1; }
  schema=$(rpc schemas.list "{\"database_id\": $database}" | jq -re '.[] | select(.name == "public") | .oid')
  table=$(rpc tables.add "{\"database_id\": $database, \"schema_oid\": $schema, \"table_name\": \"Kept table\", \"column_data_list\": [{\"name\": \"Kept column\", \"type\": \"text\"}]}" | jq -re .oid)
  column=$(rpc columns.list "{\"database_id\": $database, \"table_oid\": $table}" | jq -re '.[] | select(.name == "Kept column") | .id')
  rpc records.add "{\"database_id\": $database, \"table_oid\": $table, \"record_def\": {\"$column\": \"Kept row\"}}" >/dev/null
  printf 'name,place\nKept file,Kept place\n' >"$work/kept.csv"
  web api/db/v0/data_files/ -F "file=@$work/kept.csv;type=text/csv" -F header=true >/dev/null
  ;;
verify)
  web auth/login/ -o /dev/null
  home=$(web auth/login/ -o /dev/null -w '%{redirect_url}' -d username=keeper -d password=Kept-by-Deplo-2026)
  [ -n "$home" ] || { echo "cannot log in" >&2; exit 1; }
  database=$(rpc databases.configured.list '{}' | jq -re '.[] | select(.nickname == "Kept database") | .id') || { echo "the database is gone" >&2; exit 1; }
  schema=$(rpc schemas.list "{\"database_id\": $database}" | jq -re '.[] | select(.name == "public") | .oid')
  table=$(rpc tables.list "{\"database_id\": $database, \"schema_oid\": $schema}" | jq -re '.[] | select(.name == "Kept table") | .oid') || { echo "the table is gone" >&2; exit 1; }
  rows "$database" "$table" | jq -e 'any(.results[][]; . == "Kept row")' >/dev/null || { echo "the row is gone" >&2; exit 1; }
  file=$(web api/db/v0/data_files/ | jq -re '.results[0].id') || { echo "the uploaded file is gone" >&2; exit 1; }
  table=$(rpc tables.import "{\"database_id\": $database, \"schema_oid\": $schema, \"data_file_id\": $file, \"table_name\": \"Kept import $(date +%s)\"}" | jq -re .oid) || { echo "the uploaded file lost its content" >&2; exit 1; }
  rows "$database" "$table" | jq -e 'any(.results[][]; . == "Kept place")' >/dev/null || { echo "the uploaded file lost its rows" >&2; exit 1; }
  rpc tables.delete "{\"database_id\": $database, \"table_oid\": $table}" >/dev/null
  ;;
esac
