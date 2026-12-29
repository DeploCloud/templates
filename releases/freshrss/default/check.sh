#!/bin/sh
# The first setup, an account with a feed and a starred article, and an extension of one's own.
set -eu
url=$2
app=$3-freshrss-1
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: GoogleLogin auth=${token:-}" "$url/api/greader.php/$path" "$@"
}
case $1 in
seed)
  docker exec -u www-data "$app" ./cli/do-install.php --default-user keeper --base-url https://app.example.com --title "Kept reader" --api-enabled --db-type sqlite >/dev/null
  docker exec -u www-data "$app" ./cli/create-user.php --user keeper --password Kept-by-Deplo-2026 --api-password Kept-by-Deplo-2026 --no-default-feeds >/dev/null
  docker exec -i -u www-data "$app" sh -c 'cat >/tmp/starred.json && ./cli/import-for-user.php --user keeper --filename /tmp/starred.json' >/dev/null <<'JSON'
{"items": [{
  "id": "kept-article", "title": "Kept article", "published": 1767225600, "author": "Keeper",
  "alternate": [{"href": "https://kept.example.com/article", "type": "text/html"}],
  "content": {"content": "<p>Kept text</p>"},
  "categories": ["user/-/state/com.google/starred"],
  "origin": {"title": "Kept feed", "feedUrl": "https://kept.example.com/feed.xml", "htmlUrl": "https://kept.example.com/", "disable": "true"}
}]}
JSON
  # An extension is a folder its owner copies in the volume.
  docker exec "$app" sh -c 'mkdir -p extensions/xExtension-Kept/static && echo "/* Kept style */" >extensions/xExtension-Kept/static/kept.css'
  ;;
verify)
  token=$(api accounts/ClientLogin -d Email=keeper -d Passwd=Kept-by-Deplo-2026 | sed -n 's/^Auth=//p')
  [ -n "$token" ] || { echo "cannot log in" >&2; exit 1; }
  api "reader/api/0/subscription/list?output=json" | jq -e 'any(.subscriptions[]; .title == "Kept feed")' >/dev/null || { echo "the feed is gone" >&2; exit 1; }
  api "reader/api/0/stream/contents/user/-/state/com.google/starred" | jq -e 'any(.items[]; .title == "Kept article" and (tostring | contains("Kept text")))' >/dev/null ||
    { echo "the starred article is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/ext.php?f=xExtension-Kept/static/kept.css" | grep -q "Kept style" || { echo "the extension is gone" >&2; exit 1; }
  ;;
esac
