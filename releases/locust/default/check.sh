#!/bin/sh
# The app keeps nothing: it signs in and runs a short load test, against its own sign-in page.
set -eu
[ "$1" = verify ] || exit 0
url=$2
password=$(docker exec "$3-locust-1" printenv LOGIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Host: app.example.com" -H "Origin: https://app.example.com" "$url/$path" "$@"
}
web login >/dev/null
web login_submit -o /dev/null -d username=admin --data-urlencode "password=$password"
web swarm -d user_count=2 -d spawn_rate=2 -d host=http://127.0.0.1:8089 -d paths=/login | jq -e .success >/dev/null || { echo "the load test does not start" >&2; exit 1; }
for _ in $(seq 20); do
  sleep 2
  stats=$(web stats/requests)
  ! echo "$stats" | jq -e 'any(.stats[]; .name == "/login" and .num_requests > 3 and .num_failures == 0)' >/dev/null || break
done
web stop -X POST >/dev/null
echo "$stats" | jq -e 'any(.stats[]; .name == "/login" and .num_requests > 3 and .num_failures == 0)' >/dev/null || { echo "the load test sends nothing: $stats" >&2; exit 1; }
