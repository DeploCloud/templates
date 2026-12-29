#!/bin/sh
# An index with a document and an account that may read it, through the app's own API.
set -eu
password=$(docker exec "$3-elasticsearch-1" printenv ELASTIC_PASSWORD)
url=$2
api() {
  user=$1
  path=$2
  shift 2
  curl -fsS -m 60 -u "$user" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api "elastic:$password" "kept/_doc/1?refresh=true" -X PUT --data '{"title": "Kept title", "text": "Kept text"}' >/dev/null
  api "elastic:$password" _security/user/keeper --data '{"password": "Kept-by-Deplo-2026", "roles": ["viewer"], "email": "keeper@example.com"}' >/dev/null
  ;;
verify)
  api "keeper:Kept-by-Deplo-2026" _security/_authenticate >/dev/null || { echo "the account is gone" >&2; exit 1; }
  api "keeper:Kept-by-Deplo-2026" "kept/_search?q=title:kept" | jq -e '.hits.hits[0]._source.text == "Kept text"' >/dev/null ||
    { echo "the document is gone" >&2; exit 1; }
  ;;
esac
