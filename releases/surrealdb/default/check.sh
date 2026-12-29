#!/bin/sh
# A database with a user of its own and a record that user reads, through the HTTP API.
set -eu
url=$2
root=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$3-surrealdb-1" | sed -n 's/^SURREAL_PASS=//p')
sql() {
  query=$1
  shift
  answer=$(curl -fsS -m 30 -H "Accept: application/json" -H "Surreal-NS: kept" -H "Surreal-DB: kept" "$url/sql" --data-binary "$query" "$@")
  echo "$answer" | jq -ce 'select(all(.[]; .status == "OK")) | .[-1].result' || { echo "$query: $answer" >&2; return 1; }
}
case $1 in
seed)
  sql "DEFINE NAMESPACE IF NOT EXISTS kept; DEFINE DATABASE IF NOT EXISTS kept; RETURN true" -u "root:$root" >/dev/null
  sql "DEFINE USER keeper ON DATABASE PASSWORD 'Kept-by-Deplo-2026' ROLES EDITOR; CREATE note:kept SET text = 'Kept text'" -u "root:$root" >/dev/null
  ;;
verify)
  token=$(curl -fsS -m 30 -H "Accept: application/json" "$url/signin" --data '{"ns": "kept", "db": "kept", "user": "keeper", "pass": "Kept-by-Deplo-2026"}' | jq -re .token) ||
    { echo "cannot log in" >&2; exit 1; }
  sql "SELECT * FROM note" -H "Authorization: Bearer $token" | jq -e '.[0].text == "Kept text"' >/dev/null || { echo "the record is gone" >&2; exit 1; }
  sql "INFO FOR ROOT" -u "root:$root" >/dev/null || { echo "the root password changed" >&2; exit 1; }
  ;;
esac
