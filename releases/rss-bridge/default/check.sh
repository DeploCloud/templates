#!/bin/sh
# A feed it has made, here from another feed of its own. A reader that asks again with a date hears that nothing
# changed since, as long as the copy it keeps is there. Without that copy it makes the feed again.
set -eu
url=$2
token=$(docker exec "$3-rss-bridge-1" printenv RSSBRIDGE_authentication_token)
source="http://localhost/?action=display&bridge=Demo&context=testCheckbox&testCheckbox=on&format=Atom&token=$token"
feed() {
  curl -fsS -m 60 -G "$url/" -d action=display -d bridge=FeedMerge -d format=Json -d "token=$token" \
    --data-urlencode "feed_name=Kept feed" --data-urlencode "feed_1=$source" "$@"
}
case $1 in
seed)
  feed | jq -e '.items[0].title == "Test"' >/dev/null || { echo "no feed: $(feed)" >&2; exit 1; }
  ;;
verify)
  answer=$(feed -o /dev/null -w '%{http_code}' -H "If-Modified-Since: $(date -u '+%a, %d %b %Y %H:%M:%S GMT')")
  [ "$answer" = 304 ] || { echo "the kept feed is gone: $answer" >&2; exit 1; }
  ;;
esac
