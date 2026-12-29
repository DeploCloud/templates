#!/bin/sh
# The first account, then a page with an uploaded picture, through the app's own admin API.
set -eu
url=$2
picture=$(mktemp)
trap 'rm -f "$picture"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$picture"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-API-Token: ${token:-}" "$url/api/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  token=$(json auth/setup --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "email": "keeper@example.com"}' | jq -re .data.access_token)
  json pages --data '{"route": "/kept-page", "title": "Kept page", "template": "default", "content": "Kept text", "header": {"published": true}}' >/dev/null
  api pages/kept-page/media -F "file=@$picture;filename=kept.png;type=image/png" >/dev/null
  ;;
verify)
  token=$(json auth/token --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .data.access_token) || { echo "cannot log in" >&2; exit 1; }
  api pages/kept-page | jq -e '.data | .title == "Kept page" and .content == "Kept text"' >/dev/null || { echo "the page is gone from the admin" >&2; exit 1; }
  curl -fsS -m 30 "$url/kept-page" | grep -q "Kept text" || { echo "the site does not show the page" >&2; exit 1; }
  curl -fsS -m 30 "$url/kept-page/kept.png" | cmp -s - "$picture" || { echo "the picture lost its file" >&2; exit 1; }
  ;;
esac
