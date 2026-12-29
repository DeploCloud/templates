#!/bin/sh
# A table with a row and an account that may read it, through the app's own API.
set -eu
password=$(docker exec "$3-clickhouse-1" printenv CLICKHOUSE_PASSWORD)
url=$2
sql() {
  curl -fsS -m 60 -u "$1" "$url/" --data-binary "$2"
}
case $1 in
seed)
  sql "default:$password" "CREATE TABLE kept (id UInt32, text String) ENGINE = MergeTree ORDER BY id"
  sql "default:$password" "INSERT INTO kept VALUES (1, 'Kept text')"
  sql "default:$password" "CREATE USER keeper IDENTIFIED BY 'Kept-by-Deplo-2026'"
  sql "default:$password" "GRANT SELECT ON default.kept TO keeper"
  ;;
verify)
  sql "keeper:Kept-by-Deplo-2026" "SELECT 1" >/dev/null || { echo "the account is gone" >&2; exit 1; }
  [ "$(sql "keeper:Kept-by-Deplo-2026" "SELECT text FROM default.kept WHERE id = 1")" = "Kept text" ] || { echo "the row is gone" >&2; exit 1; }
  ;;
esac
