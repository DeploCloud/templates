#!/bin/sh
# A category, a feed and a starred entry with its text, through the app's own API.
set -eu
password=$(docker exec "$3-miniflux-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/v1/$path" "$@"
}
url=$2
case $1 in
seed)
  api import -X POST -H "Content-Type: application/xml" --data '<opml version="2.0"><body><outline text="Kept category">
    <outline text="Kept feed" type="rss" xmlUrl="https://feed.invalid/rss" htmlUrl="https://feed.invalid/"/>
  </outline></body></opml>' >/dev/null
  feed=$(api feeds | jq -e '.[] | select(.title == "Kept feed") | .id')
  api "feeds/$feed/entries/import" -X POST --data '{
    "url": "https://feed.invalid/1", "title": "Kept entry", "content": "<p>Kept text</p>", "status": "unread", "starred": true
  }' >/dev/null
  ;;
verify)
  api "entries?starred=true&status=unread" | jq -e '.entries[] | select(
    .title == "Kept entry" and (.content | contains("Kept text")) and
    .feed.title == "Kept feed" and .feed.category.title == "Kept category"
  )' >/dev/null || { echo "the starred entry is gone" >&2; exit 1; }
  ;;
esac
