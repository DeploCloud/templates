#!/bin/sh
# A database, a row in it and a user who may read it, through the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-phpmyadmin-db-1" printenv MARIADB_ROOT_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsSL -m 60 -b "$work/jar" -c "$work/jar" "$url/index.php?route=$path" "$@"
}
login() {
  : >"$work/jar"
  web / >"$work/page"
  field() { grep -o "name=\"$1\" value=\"[^\"]*\"" "$work/page" | head -n 1 | cut -d '"' -f 4; }
  web / --data-urlencode "pma_username=$1" --data-urlencode "pma_password=$2" -d server=1 --data-urlencode "set_session=$(field set_session)" --data-urlencode "token=$(field token)" >"$work/home"
  token=$(grep -o 'token:"[^"]*"' "$work/home" | head -n 1 | cut -d '"' -f 2)
  grep -q "logged_in:true\|route=/logout" "$work/home" || { echo "$1 cannot log in" >&2; exit 1; }
}
sql() {
  path=$1
  answer=$(web "$path" -d ajax_request=true -d server=1 --data-urlencode "token=$token" --data-urlencode "sql_query=$2")
  printf '%s' "$answer" | jq -e .success >/dev/null || { echo "$2 answers $answer" >&2; exit 1; }
}
case $1 in
seed)
  login root "$password"
  sql /import "CREATE DATABASE kept; CREATE TABLE kept.notes (id INT PRIMARY KEY, body TEXT); INSERT INTO kept.notes VALUES (1, 'Kept text');
    CREATE USER keeper IDENTIFIED BY 'Kept-by-Deplo-2026'; GRANT SELECT ON kept.* TO keeper"
  ;;
verify)
  login keeper Kept-by-Deplo-2026
  sql /sql "SELECT body FROM kept.notes"
  printf '%s' "$answer" | grep -q "Kept text" || { echo "the row is gone" >&2; exit 1; }
  ;;
esac
