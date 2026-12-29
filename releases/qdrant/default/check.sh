#!/bin/sh
# A collection with a vector and its text, under an alias, and a snapshot of it, through the app's own API.
set -eu
url=$2
key=$(docker exec "$3-qdrant-1" printenv QDRANT__SERVICE__API_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "api-key: $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api collections/kept -X PUT --data '{"vectors": {"size": 4, "distance": "Dot"}}' >/dev/null
  api "collections/kept/points?wait=true" -X PUT --data '{"points": [
    {"id": 1, "vector": [0.1, 0.2, 0.3, 0.4], "payload": {"text": "Kept text"}}, {"id": 2, "vector": [-0.1, -0.2, -0.3, -0.4], "payload": {"text": "Other text"}}
  ]}' >/dev/null
  api collections/aliases --data '{"actions": [{"create_alias": {"collection_name": "kept", "alias_name": "keeper"}}]}' >/dev/null
  api collections/kept/snapshots -X POST >/dev/null
  ;;
verify)
  api collections/keeper/points/query --data '{"query": [0.1, 0.2, 0.3, 0.4], "limit": 1, "with_payload": true}' |
    jq -e '.result.points[0] | .id == 1 and .payload.text == "Kept text"' >/dev/null || { echo "the vector is gone" >&2; exit 1; }
  snapshot=$(api collections/kept/snapshots | jq -ce '.result[0] // empty') || { echo "the snapshot is gone" >&2; exit 1; }
  [ "$(api "collections/kept/snapshots/$(echo "$snapshot" | jq -r .name)" | sha256sum | cut -d ' ' -f 1)" = "$(echo "$snapshot" | jq -re .checksum)" ] ||
    { echo "the snapshot lost its content" >&2; exit 1; }
  ;;
esac
