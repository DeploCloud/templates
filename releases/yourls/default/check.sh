#!/bin/sh
# The first setup, a short link with a click, and a page of the user's own, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-yourls-1" printenv YOURLS_PASS)
api() {
  action=$1
  shift
  curl -fsS -m 30 "$url/yourls-api.php" -d format=json -d "action=$action" -d username=admin --data-urlencode "password=$password" "$@"
}
follow() { curl -sS -m 30 -A "Mozilla/5.0" -o /dev/null -w '%{redirect_url}' "$url/kept"; }
case $1 in
seed)
  curl -fsS -m 60 -o /dev/null "$url/admin/install.php" -d "install=Install YOURLS"
  api shorturl -d keyword=kept --data-urlencode "url=https://example.com/kept" --data-urlencode "title=Kept link" >/dev/null
  follow >/dev/null
  # Pages are files the user puts here.
  docker exec "$3-yourls-1" sh -c 'echo "Kept page" >/var/www/html/user/pages/keptpage.php'
  ;;
verify)
  api url-stats -d shorturl=kept | jq -e '.link | .url == "https://example.com/kept" and .title == "Kept link" and (.clicks | tonumber) >= 1' >/dev/null ||
    { echo "the link is gone" >&2; exit 1; }
  [ "$(follow)" = https://example.com/kept ] || { echo "the link leads nowhere" >&2; exit 1; }
  curl -fsS -m 30 "$url/keptpage" | grep -q "Kept page" || { echo "the page is gone" >&2; exit 1; }
  ;;
esac
