#!/bin/sh
# A graph and an access token for other apps, kept in that graph to use it again, through the browser's own API.
set -eu
url=$2
password=$(docker exec "$3-falkordb-1" printenv FALKORDB_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/api/$path" "$@"
}
new() { curl -fsS -m 60 -H "Content-Type: application/json" "$url/api/auth/tokens/credentials" --data "{\"username\": \"default\", \"password\": \"$password\", \"name\": \"$1\"}" | jq -re .token; }
# It answers with a stream of events.
query() { api graph/kept -H "Content-Type: application/json" --data "{\"query\": \"$1\"}"; }
case $1 in
seed)
  token=$(new "Kept token")
  query "CREATE (:Person {name: 'Keeper', token: '$token'})-[:KEEPS]->(:Thing {name: 'Kept thing'})" >/dev/null
  ;;
verify)
  token=$(new check) || { echo "cannot log in" >&2; exit 1; }
  answer=$(query "MATCH (p:Person)-[:KEEPS]->(t:Thing) RETURN p.token AS token, t.name AS name")
  echo "$answer" | grep -q "Kept thing" || { echo "the graph is gone: $answer" >&2; exit 1; }
  token=$(echo "$answer" | grep -o 'eyJ[A-Za-z0-9_.-]*' | head -n 1)
  query "MATCH (t:Thing) RETURN t.name" | grep -q "Kept thing" || { echo "the token does not work any more" >&2; exit 1; }
  ;;
esac
