#!/bin/sh
# A page it watches (this repository's license, on GitHub: it refuses private addresses) with the text it saved, a
# notification address with a password, a group with that address, and the API key other apps use: the watch's title holds it, so a new key shows.
set -eu
url=$2
key=$(curl -fsS -m 30 "$url/settings" | sed -n 's/.*id="api-key"[^>]*>\([^<]*\)<.*/\1/p')
[ -n "$key" ] || { echo "the settings show no API key" >&2; exit 1; }
page=https://raw.githubusercontent.com/DeploCloud/templates/main/LICENSE
notify=json://keeper:Kept-by-Deplo-2026@kept.example.com
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "x-api-key: $key" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  api notifications --data "{\"notification_urls\": [\"$notify\"]}" >/dev/null
  api tag --data "{\"title\": \"Kept group\", \"notification_urls\": [\"$notify\"]}" >/dev/null
  id=$(api watch --data "{\"url\": \"$page\", \"title\": \"Kept with $key\"}" | jq -re .uuid)
  api "watch/$id?recheck=true" >/dev/null
  for _ in $(seq 45); do
    api "watch/$id/history/latest" >/dev/null 2>&1 && exit 0
    sleep 2
  done
  echo "it never saved the page: $(api "watch/$id" | jq -c '{last_checked, last_error}')" >&2
  exit 1
  ;;
verify)
  watch=$(api watch | jq -ce --arg page "$page" 'to_entries[] | select(.value.url == $page)') || { echo "the watch is gone" >&2; exit 1; }
  echo "$watch" | jq -e --arg title "Kept with $key" '.value.title == $title' >/dev/null || { echo "the API key is another one" >&2; exit 1; }
  api "watch/$(echo "$watch" | jq -r .key)/history/latest" | grep -q "MIT License" || { echo "the saved page is gone" >&2; exit 1; }
  api notifications | jq -e --arg notify "$notify" '.notification_urls | index($notify) != null' >/dev/null || { echo "the notification address is gone" >&2; exit 1; }
  group=$(api tags | jq -re '.[] | select(.title == "Kept group") | .uuid') || { echo "the group is gone" >&2; exit 1; }
  api "tag/$group" | jq -e --arg notify "$notify" '.notification_urls | index($notify) != null' >/dev/null || { echo "the group's notification address is gone" >&2; exit 1; }
  ;;
esac
