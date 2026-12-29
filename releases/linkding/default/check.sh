#!/bin/sh
# A tagged bookmark with a file and a token for other apps, by the user who signs in, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-linkding-1" printenv LD_SUPERUSER_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-CSRFToken: $(awk '$6 == "ld_csrftoken" {print $7}' "$work/jar")" "$url/$path" "$@"
}
touch "$work/jar"
web login/ -o /dev/null
web login/ -o /dev/null --data-urlencode username=admin --data-urlencode "password=$password"
web api/user/profile/ >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  web settings/integrations/create-api-token -o /dev/null -d name=kept
  token=$(web settings/integrations | tr '\n' ' ' | sed -n 's/.*value="\([0-9a-f]*\)"[^>]*id="new-token-key".*/\1/p')
  [ -n "$token" ] || { echo "no token" >&2; exit 1; }
  id=$(web "api/bookmarks/?disable_scraping&disable_html_snapshot" -H "Content-Type: application/json" \
    --data "{\"url\": \"https://app.example.com/kept\", \"title\": \"Kept bookmark\", \"notes\": \"$token\", \"tag_names\": [\"kept\"]}" | jq -re .id)
  printf 'Kept file' >"$work/kept.txt"
  web "api/bookmarks/$id/assets/upload/" -o /dev/null -F "file=@$work/kept.txt;type=text/plain"
  ;;
verify)
  bookmark=$(web "api/bookmarks/?q=%23kept" | jq -ce '.results[] | select(.title == "Kept bookmark" and .tag_names == ["kept"])') || { echo "the bookmark is gone" >&2; exit 1; }
  id=$(echo "$bookmark" | jq -r .id)
  curl -fsS -m 30 -o /dev/null -H "Authorization: Token $(echo "$bookmark" | jq -r .notes)" "$url/api/bookmarks/$id/" || { echo "the token does not work any more" >&2; exit 1; }
  file=$(web "api/bookmarks/$id/assets/" | jq -re '.results[] | select(.display_name == "kept.txt") | .id') || { echo "its file is gone" >&2; exit 1; }
  [ "$(web "api/bookmarks/$id/assets/$file/download/")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
