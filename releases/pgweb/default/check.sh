#!/bin/sh
# It keeps nothing: the sign-in, and a table read from a database of this script's own, are all there is.
set -eu
url=$2
password=$(docker exec "$3-pgweb-1" printenv PGWEB_AUTH_PASS)
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/api/info")" = 401 ] || { echo "it lets in who does not sign in" >&2; exit 1; }
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "x-session-id: kept" "$url/api/$path" "$@"
}
db=$3-kept-db
trap 'docker rm -fv "$db" >/dev/null 2>&1' EXIT
docker run -d --name "$db" --network "$3_default" -e POSTGRES_PASSWORD=kept \
  postgres:17.12-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325 >/dev/null
for _ in $(seq 60); do
  api connect --data-urlencode "url=postgres://postgres:kept@$db:5432/postgres?sslmode=disable" >/dev/null 2>&1 && break
  sleep 1
done
api query --data-urlencode "query=create table kept as select 'Kept text' as text" >/dev/null
api tables/kept/rows | jq -e '.rows == [["Kept text"]]' >/dev/null || { echo "it does not show the table" >&2; exit 1; }
