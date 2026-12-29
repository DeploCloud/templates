#!/bin/sh
# A database of its own with a document, the user who owns it and a small service that reads it, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "keeper:Kept-by-Deplo-2026" "$url/_db/kept/$path" "$@"
}
case $1 in
seed)
  curl -fsS -m 60 -o /dev/null -u "root:$(docker exec "$3-arangodb-1" printenv ARANGO_ROOT_PASSWORD)" "$url/_api/database" \
    --data '{"name": "kept", "users": [{"username": "keeper", "passwd": "Kept-by-Deplo-2026"}]}'
  api _api/collection --data '{"name": "kept"}' >/dev/null
  api _api/document/kept --data '{"_key": "kept", "text": "Kept text"}' >/dev/null
  api "_api/foxx?mount=/kept" -H "Content-Type: application/javascript" --data-binary '
    const router = require("@arangodb/foxx/router")();
    const { query } = require("@arangodb");
    module.context.use(router);
    router.get((req, res) => res.json(query`FOR one IN kept RETURN one.text`.toArray()));' >/dev/null
  ;;
verify)
  api _api/document/kept/kept | jq -e '.text == "Kept text"' >/dev/null || { echo "the document is gone, or its user" >&2; exit 1; }
  # A service starts a little after the database.
  for _ in $(seq 30); do
    answer=$(api kept 2>&1) && [ "$answer" = '["Kept text"]' ] && exit
    sleep 2
  done
  echo "the service is gone: $answer" >&2
  exit 1
  ;;
esac
