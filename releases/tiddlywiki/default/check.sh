#!/bin/sh
# A note with a tag, through the app's own API. The app keeps it in memory first, so the seed waits for its file.
set -eu
url=$2
password=$(docker exec "$3-tiddlywiki-1" printenv TW_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "X-Requested-With: TiddlyWiki" "$url/$path" "$@"
}
case $1 in
seed)
  api recipes/default/tiddlers/Kept%20note -X PUT -H "Content-Type: application/json" --data '{"title": "Kept note", "tags": "kept", "text": "Kept text"}'
  for _ in $(seq 30); do
    docker exec "$3-tiddlywiki-1" grep -rqs "Kept text" /home/node/wiki/tiddlers && exit
    sleep 1
  done
  echo "the note was never written" >&2
  exit 1
  ;;
verify)
  api recipes/default/tiddlers/Kept%20note | jq -e '.text == "Kept text" and (.tags | contains("kept"))' >/dev/null || { echo "the note is gone" >&2; exit 1; }
  ;;
esac
