#!/bin/sh
# A user, documents sent through the Dev Tools and a saved dashboard, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-opensearch-1" printenv OPENSEARCH_INITIAL_ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "osd-xsrf: true" -H "Content-Type: application/json" "$url/$path" "$@"
}
login() { api auth/login --data "{\"username\": \"$1\", \"password\": \"$2\"}" >/dev/null 2>&1; }
dev() { api "api/console/proxy?method=$1&path=$2" --data "${3:-}"; }
for _ in $(seq 60); do
  login admin "$password" && ready=1 && break
  sleep 2
done
[ -n "${ready:-}" ] || { echo "cannot log in" >&2; exit 1; }
! login kibanaserver kibanaserver || { echo "a known password still works" >&2; exit 1; }
login admin "$password"
case $1 in
seed)
  api api/v1/configuration/internalusers/keeper --data '{"password": "Kept-by-Deplo-2026", "backend_roles": ["admin"], "attributes": {}}' >/dev/null
  for _ in $(seq 20); do
    login keeper Kept-by-Deplo-2026 && break
    sleep 1
  done
  dev PUT kept/_doc/1%3Frefresh%3Dtrue '{"text": "Kept text", "amount": 42}' >/dev/null
  api api/saved_objects/index-pattern/kept --data '{"attributes": {"title": "kept"}}' >/dev/null
  api api/saved_objects/dashboard/kept --data '{"attributes": {"title": "Kept dashboard", "description": "Kept description", "panelsJSON": "[]"}}' >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026 || { echo "the user is gone" >&2; exit 1; }
  dev POST kept/_search '{"query": {"match": {"text": "kept"}}}' | jq -e '.hits.hits[0]._source | .text == "Kept text" and .amount == 42' >/dev/null || { echo "the document is gone" >&2; exit 1; }
  api "api/saved_objects/_find?type=dashboard" | jq -e 'any(.saved_objects[]; .attributes.title == "Kept dashboard" and .attributes.description == "Kept description")' >/dev/null ||
    { echo "the dashboard is gone" >&2; exit 1; }
  ;;
esac
