#!/bin/sh
# A server whose saved password still opens a database of this script's own, and a query file.
set -eu
url=$2
work=$(mktemp -d)
db=$3-kept-db
trap 'rm -rf "$work"; docker rm -fv "$db" >/dev/null 2>&1' EXIT
token=
web() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -b "$work/jar" -c "$work/jar" -H "X-pgA-CSRFToken: $token" "$url/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
token=$(web login | grep -oE 'csrfToken(&#34;|"): *(&#34;|")[^"&]+' | head -n 1 | sed 's/.*[";]//')
web authenticate/login -o /dev/null --data-urlencode "csrf_token=$token" -d email=admin@example.com --data-urlencode "password=$(docker exec "$3-pgadmin-1" printenv PGADMIN_DEFAULT_PASSWORD)"
token=$(web browser/js/utils.js | sed -n "s/.*pgAdmin\['csrf_token'\] = '\([^']*\)'.*/\1/p")
[ -n "$token" ] || { echo "cannot log in" >&2; exit 1; }
send() { web "$1" -H "Content-Type: application/json" --data "$2"; }
group=$(web browser/nodes/ | jq -re '[.data[] | select(._type == "server_group")][0]._id')
docker run -d --name "$db" --network "$3_default" --network-alias kept-db -e POSTGRES_USER=keeper -e POSTGRES_PASSWORD=kept-secret \
  postgres:17.12-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325 >/dev/null
for _ in $(seq 60); do
  docker exec "$db" pg_isready -q -h 127.0.0.1 && break
  sleep 1
done
case $1 in
seed)
  send "browser/server/obj/$group/" '{"name": "Kept server", "host": "kept-db", "port": 5432, "db": "postgres", "username": "keeper", "password": "kept-secret", "save_password": true, "connect_now": true, "connection_params": [{"name": "sslmode", "value": "prefer", "keyword": "sslmode"}]}' |
    jq -e '.node.connected and .node.is_password_saved' >/dev/null || { echo "it does not reach the server" >&2; exit 1; }
  send file_manager/save_file/ '{"file_name": "/kept.sql", "file_content": "select 1 as kept;"}' >/dev/null
  ;;
verify)
  server=$(web "browser/server/nodes/$group/" | jq -re '.result[] | select(.label == "Kept server") | ._id') || { echo "the server is gone" >&2; exit 1; }
  send "browser/server/connect/$group/$server" '{}' | jq -e .data.connected >/dev/null || { echo "its password is gone" >&2; exit 1; }
  [ "$(send file_manager/load_file/ '{"file_name": "/kept.sql"}')" = "select 1 as kept;" ] || { echo "the query file is gone" >&2; exit 1; }
  ;;
esac
