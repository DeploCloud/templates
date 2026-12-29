#!/bin/sh
# A collection with a document, and a key that may only search it and still finds it, through the app's own API.
set -eu
url=$2
master=$(docker exec "$3-typesense-1" printenv TYPESENSE_API_KEY)
api() {
  key=$1 path=$2
  shift 2
  curl -fsS -m 30 -H "X-TYPESENSE-API-KEY: $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api "$master" collections --data '{"name": "kept", "fields": [{"name": "title", "type": "string"}, {"name": "price", "type": "int32"}]}' >/dev/null
  api "$master" collections/kept/documents --data '{"id": "kept", "title": "Kept marmalade", "price": 42}' >/dev/null
  api "$master" keys --data '{"description": "Kept key", "actions": ["documents:search"], "collections": ["kept"], "value": "Kept-by-Deplo-2026"}' >/dev/null
  ;;
verify)
  # A typo, as visitors make them.
  api Kept-by-Deplo-2026 "collections/kept/documents/search?q=marmelade&query_by=title" |
    jq -e '.hits[0].document | .title == "Kept marmalade" and .price == 42' >/dev/null || { echo "the search finds nothing" >&2; exit 1; }
  api "$master" keys | jq -e 'any(.keys[]; .description == "Kept key")' >/dev/null || { echo "the key is gone" >&2; exit 1; }
  ;;
esac
