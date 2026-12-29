#!/bin/sh
# An uploaded table, a view of it and a connection with its password, through the app's own API. The connection leads
# to the app's own MySQL port, which asks for that password.
set -eu
url=$2
password=$(docker exec "$3-mindsdb-1" printenv MINDSDB_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
sql() {
  answer=$(jq -n --arg query "$1" '{$query}' | api sql/query -H "Content-Type: application/json" --data @-)
  echo "$answer" | jq -ce 'select(.type != "error")' || { echo "$1: $answer" >&2; return 1; }
}
token=$(api login -H "Content-Type: application/json" --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -r '.token // empty') || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  printf 'id,text\n1,Kept text\n2,Other text\n' | api files/kept -X PUT -F "file=@-;filename=kept.csv;type=text/csv" -F original_file_name=kept.csv >/dev/null
  sql "CREATE VIEW mindsdb.kept_view AS (SELECT * FROM files.kept WHERE id = 1)" >/dev/null
  sql "CREATE DATABASE kept_db WITH ENGINE = 'mysql', PARAMETERS = {'host': '127.0.0.1', 'port': 47335, 'user': 'admin', 'password': '$password', 'database': 'files'}" >/dev/null
  ;;
verify)
  sql "SELECT text FROM mindsdb.kept_view" | jq -e '.data == [["Kept text"]]' >/dev/null || { echo "the view or its table is gone" >&2; exit 1; }
  sql "SELECT text FROM kept_db.kept WHERE id = 2" | jq -e '.data == [["Other text"]]' >/dev/null || { echo "the connection is gone, or its password" >&2; exit 1; }
  ;;
esac
