#!/bin/sh
# A collection with two documents, found again by their embeddings, through the app's own API.
set -eu
url=$2/api/v2/tenants/default_tenant/databases/default_database/collections
token=$(docker exec "$3-chroma-gateway-1" printenv CHROMA_TOKEN)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Chroma-Token: $token" -H "Content-Type: application/json" "$url$path" "$@"
}
case $1 in
seed)
  id=$(api "" --data '{"name": "kept", "metadata": {"text": "Kept collection"}}' | jq -re .id)
  api "/$id/add" --data '{
    "ids": ["kept", "other"], "embeddings": [[0.1, 0.2, 0.3], [0.9, -0.8, 0.7]],
    "documents": ["Kept text", "Other text"], "metadatas": [{"by": "keeper"}, {"by": "other"}]
  }' >/dev/null
  ;;
verify)
  id=$(api /kept | jq -re 'select(.metadata.text == "Kept collection") | .id') || { echo "the collection is gone" >&2; exit 1; }
  api "/$id/query" --data '{"query_embeddings": [[0.1, 0.2, 0.3]], "n_results": 1, "include": ["documents", "metadatas"]}' |
    jq -e '.ids[0] == ["kept"] and .documents[0] == ["Kept text"] and .metadatas[0][0].by == "keeper"' >/dev/null || { echo "the document is gone" >&2; exit 1; }
  ;;
esac
