#!/bin/sh
# A table with a row, who may read it and a REST endpoint for it, through the app's own API.
set -eu
url=$2
secret=$(docker exec "$3-hasura-1" printenv HASURA_GRAPHQL_ADMIN_SECRET)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Hasura-Admin-Secret: $secret" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api v2/query --data '{"type": "run_sql", "args": {"source": "default", "sql": "create table kept (id serial primary key, owner text not null, text text not null)"}}' >/dev/null
  api v1/metadata --data '{"type": "bulk", "args": [
    {"type": "pg_track_table", "args": {"source": "default", "table": "kept"}},
    {"type": "pg_create_select_permission", "args": {"source": "default", "table": "kept", "role": "keeper",
      "permission": {"columns": ["text"], "filter": {"owner": {"_eq": "X-Hasura-User-Id"}}}}},
    {"type": "create_query_collection", "args": {"name": "allowed-queries", "definition": {"queries": [{"name": "kept", "query": "query kept { kept { text } }"}]}}},
    {"type": "create_rest_endpoint", "args": {"name": "kept", "url": "kept", "methods": ["GET"],
      "definition": {"query": {"collection_name": "allowed-queries", "query_name": "kept"}}}}
  ]}' >/dev/null
  api v1/graphql --data '{"query": "mutation { insert_kept(objects: [{owner: \"keeper\", text: \"Kept text\"}, {owner: \"other\", text: \"Other text\"}]) { affected_rows } }"}' |
    jq -e '.data.insert_kept.affected_rows == 2' >/dev/null
  ;;
verify)
  # As the keeper, who sees one of the two rows.
  answer=$(api api/rest/kept -H "X-Hasura-Role: keeper" -H "X-Hasura-User-Id: keeper") || { echo "the endpoint is gone" >&2; exit 1; }
  echo "$answer" | jq -e '.kept | length == 1 and .[0].text == "Kept text"' >/dev/null || { echo "the row is gone: $answer" >&2; exit 1; }
  ;;
esac
