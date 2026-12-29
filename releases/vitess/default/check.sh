#!/bin/sh
# A table with a row, written like an app does, and the routing schema of its keyspace. The admin page has to show both.
set -eu
url=$2
tablet=$3-vitess-vttablet-1
user=$(docker exec "$3-vitess-vtgate-1" printenv VITESS_MYSQL_USER)
password=$(docker exec "$3-vitess-vtgate-1" printenv VITESS_MYSQL_PASSWORD)
keyspace=$(docker exec "$tablet" printenv VITESS_KEYSPACE)
login=$(docker exec "$3-vitess-1" printenv VTADMIN_PASSWORD)
sql() { docker exec -e MYSQL_PWD="$password" "$tablet" mysql -h vitess-vtgate -P 3306 --protocol=tcp -u "$user" -N -B "$keyspace" -e "$1"; }
admin() { curl -fsS -m 30 -u "admin:$login" "$url/api/$1"; }
# The first start creates the database after the page answers.
for _ in $(seq 60); do
  sql "SHOW TABLES" >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  sql "CREATE TABLE kept (id BIGINT PRIMARY KEY, words VARCHAR(100))"
  sql "INSERT INTO kept VALUES (1, 'Kept text')"
  docker exec "$3-vitess-vtctld-1" vtctldclient --server localhost:15999 ApplyVSchema --vschema '{"tables": {"kept": {"column_list_authoritative": true, "columns": [{"name": "id"}, {"name": "words"}]}}}' "$keyspace" >/dev/null
  ;;
verify)
  words=$(sql "SELECT words FROM kept WHERE id = 1") || { echo "the table is gone" >&2; exit 1; }
  [ "$words" = "Kept text" ] || { echo "the row is gone: $words" >&2; exit 1; }
  admin "vschema/vitess/$keyspace" | jq -e '[.. | objects | select(.column_list_authoritative? == true)] | length > 0' >/dev/null || { echo "the routing schema is gone" >&2; exit 1; }
  # The page keeps what it knows of the tables for a minute.
  for _ in $(seq 40); do
    ! admin schemas | jq -e '[.. | .name?] | any(. == "kept")' >/dev/null || exit 0
    sleep 2
  done
  echo "the admin page does not show the table: $(admin schemas | cut -c 1-300)" >&2
  exit 1
  ;;
esac
