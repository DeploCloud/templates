#!/bin/sh
# The first setup, a category with the app's own release feed from github.com, a starred and tagged article, a setting and
# the API key, which the setting holds.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "keeper:Kept-by-Deplo-2026" -H "Content-Type: application/json" "$url/rest/$path" "$@"
}
case $1 in
seed)
  curl -fsS -m 60 -H "Content-Type: application/json" "$url/rest/user/initialSetup" --data '{"name": "keeper", "password": "Kept-by-Deplo-2026", "email": "keeper@example.com"}'
  category=$(api category/add --data '{"name": "Kept category"}')
  feed=$(api feed/subscribe --data "{\"url\": \"https://github.com/Athou/commafeed/releases.atom\", \"title\": \"Kept feed\", \"categoryId\": \"$category\"}")
  for _ in $(seq 60); do
    entry=$(api "feed/entries?id=$feed&readType=all" | jq -re '.entries[0].id') && break
    sleep 2
  done
  [ -n "$entry" ] || { echo "the feed has no articles" >&2; exit 1; }
  api entry/star --data "{\"id\": \"$entry\", \"starred\": true}"
  api entry/tag --data "{\"entryId\": $entry, \"tags\": [\"kept\"]}"
  api user/profile/apiKey/generate -X POST >/dev/null
  key=$(api user/profile | jq -re .apiKey)
  api user/settings | jq --arg css "/* Kept $key */" '.customCss = $css' | api user/settings --data @-
  ;;
verify)
  api user/profile >/dev/null || { echo "cannot log in" >&2; exit 1; }
  api category/get | jq -e 'any(.children[]; .name == "Kept category" and any(.feeds[]; .name == "Kept feed"))' >/dev/null || { echo "the feed is gone" >&2; exit 1; }
  title=$(api "category/entries?id=starred&readType=all" | jq -re '.entries[] | select(.feedName == "Kept feed" and .tags == ["kept"] and .content != "") | .title') || { echo "the article is gone" >&2; exit 1; }
  key=$(api user/settings | jq -re .customCss | sed -n 's|^/\* Kept \(.*\) \*/$|\1|p')
  [ -n "$key" ] || { echo "the setting is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/rest/category/entriesAsFeed?id=starred&apiKey=$key" | grep -qF "$title" || { echo "the API key is gone" >&2; exit 1; }
  ;;
esac
