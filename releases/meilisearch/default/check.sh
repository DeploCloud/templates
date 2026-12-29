#!/bin/sh
# An index with a document and a key that can only search it, through the app's own API.
set -eu
master=$(docker exec "$3-meilisearch-1" printenv MEILI_MASTER_KEY)
url=$2
api() {
  key=$1
  path=$2
  shift 2
  curl -fsS -m 30 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
search() { api "$1" indexes/kept/search --data '{"q": "kept"}' | jq -e '.hits[0].text == "Kept text"' >/dev/null; }
case $1 in
seed)
  api "$master" indexes/kept/documents --data '[{"id": 1, "title": "Kept title", "text": "Kept text"}]' >/dev/null
  api "$master" keys --data '{"name": "Kept key", "actions": ["search"], "indexes": ["kept"], "expiresAt": null}' >/dev/null
  # The document is indexed after the answer.
  for _ in $(seq 30); do
    search "$master" 2>/dev/null && break
    sleep 1
  done
  ;;
verify)
  kept=$(api "$master" keys | jq -re '.results[] | select(.name == "Kept key") | .key') || { echo "the key is gone" >&2; exit 1; }
  search "$kept" || { echo "the document is gone" >&2; exit 1; }
  ;;
esac
