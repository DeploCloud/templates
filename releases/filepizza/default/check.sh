#!/bin/sh
# A share link, through the app's own API. The files never reach the server: the links, good for an hour, are all it keeps.
# The random address of the link is noted next to them.
set -eu
url=$2
note=/data/kept.json
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Content-Type: application/json" "$url/$path" "$@"
}
api "" | grep -qi "filepizza" || { echo "the page is not the app's" >&2; exit 1; }
case $1 in
seed)
  api api/create --data '{"uploaderPeerID": "kept-sender"}' | docker exec -i "$3-filepizza-redis-1" sh -c "cat >$note"
  ;;
verify)
  link=$(docker exec "$3-filepizza-redis-1" cat "$note") || { echo "the link is gone" >&2; exit 1; }
  for slug in $(echo "$link" | jq -re '.shortSlug, .longSlug'); do
    api "api/channel/$slug" | jq -e '.uploaderPeerID == "kept-sender"' >/dev/null || { echo "the link $slug leads nowhere" >&2; exit 1; }
  done
  ;;
esac
