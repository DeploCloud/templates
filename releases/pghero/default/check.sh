#!/bin/sh
# It keeps nothing: the sign-in, and a table seen in a database of this script's own, are all there is.
set -eu
[ "$1" != inputs ] || { echo "PGHERO_DATABASE_URL=postgres://postgres:kept@kept-db:5432/postgres"; exit; }
url=$2
password=$(docker exec "$3-pghero-1" printenv PGHERO_PASSWORD)
page() { curl -fsS -m 30 -u "admin:$password" "$url/$1"; }
db=$3-kept-db
trap 'docker rm -fv "$db" >/dev/null 2>&1' EXIT
docker run -d --name "$db" --network "$3_default" --network-alias kept-db -e POSTGRES_PASSWORD=kept \
  postgres:17.12-alpine@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325 >/dev/null
for _ in $(seq 60); do
  docker exec "$db" psql -h 127.0.0.1 -U postgres -c "create table kept_table as select generate_series(1, 9000) as id" >/dev/null 2>&1 && break
  sleep 1
done
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/space")" = 401 ] || { echo "it lets in who does not sign in" >&2; exit 1; }
for _ in $(seq 30); do
  ! page space 2>/dev/null | grep -q kept_table || exit 0
  sleep 1
done
echo "it does not show the table: $(page space 2>&1 | head -c 500)" >&2
exit 1
