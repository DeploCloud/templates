#!/bin/sh
# The first setup, then a post with an uploaded picture, through the app's own API.
set -eu
url=$2
picture=$(mktemp)
trap 'rm -f "$picture"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$picture"
web() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Cookie: ${cookie:-}" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  web "?rest_route=/wp/v2/$path" -H "X-WP-Nonce: $nonce" "$@"
}
login() {
  cookie=$(web wp-login.php -o /dev/null -D - -d log=keeper -d pwd=Kept-by-Deplo-2026 | sed -n 's/^set-cookie: \([^;]*\).*/\1/Ip' | paste -sd ';' -)
  nonce=$(web "wp-admin/admin-ajax.php?action=rest-nonce") || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  web "wp-admin/install.php?step=2" -o /dev/null --data-urlencode "weblog_title=Kept site" -d user_name=keeper -d admin_email=keeper@example.com \
    -d admin_password=Kept-by-Deplo-2026 -d admin_password2=Kept-by-Deplo-2026 -d blog_public=0 -d language=
  login
  media=$(api media -H "Content-Type: image/png" -H "Content-Disposition: attachment; filename=kept.png" --data-binary "@$picture" | jq -re .id)
  api posts -H "Content-Type: application/json" --data "{\"title\": \"Kept post\", \"content\": \"Kept text\", \"status\": \"private\", \"featured_media\": $media}" >/dev/null
  ;;
verify)
  login
  [ "$(web "?rest_route=/" | jq -r .name)" = "Kept site" ] || { echo "the site lost its title" >&2; exit 1; }
  media=$(api "posts&status=private&context=edit" | jq -re '.[] | select(.title.raw == "Kept post" and .content.raw == "Kept text") | .featured_media') || { echo "the post is gone" >&2; exit 1; }
  file=$(api "media/$media" | jq -re .source_url) || { echo "the picture is gone from the library" >&2; exit 1; }
  web "${file#https://app.example.com/}" | cmp -s - "$picture" || { echo "the picture lost its file" >&2; exit 1; }
  ;;
esac
