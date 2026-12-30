#!/bin/sh
# A table with a row, written and read in the app's own SQL page.
set -eu
url=$2
password=$(docker exec "$3-adminer-db-1" printenv POSTGRES_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() { curl -fsSL -m 30 -b "$jar" -c "$jar" "$@"; }
token() { echo "$1" | grep -o "name=['\"]token['\"] value=['\"][^'\"]*" | head -n 1 | sed "s/.*['\"]//"; }
page=$(web "$url/")
page=$(web "$url/" --data-urlencode "auth[server]=PostgreSQL" -d "auth[username]=postgres" --data-urlencode "auth[password]=$password" --data-urlencode "token=$(token "$page")")
console="$url/?pgsql=PostgreSQL&username=postgres&db=postgres&ns=public&sql="
page=$(web "$console")
echo "$page" | grep -q 'name=.query' || { echo "cannot log in" >&2; exit 1; }
sql() { web "$console" --data-urlencode "query=$1" --data-urlencode "token=$(token "$page")"; }
case $1 in
seed)
  sql "CREATE TABLE kept (note text); INSERT INTO kept VALUES ('Kept text');" >/dev/null
  ;;
verify)
  sql "SELECT note FROM kept" | grep -q "Kept text" || { echo "the row is gone" >&2; exit 1; }
  ;;
esac
