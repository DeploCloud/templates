#!/bin/sh
# The first setup, then a published post with an uploaded image, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
image=$(mktemp)
trap 'rm -f "$jar" "$image"' EXIT
# One white pixel.
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg== | base64 -d >"$image"
web() {
  path=$1
  shift
  curl -fsS -m 120 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "Origin: https://app.example.com" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  web "ghost/api/admin/$path" -H "Content-Type: application/json" "$@"
}
login() {
  api session/ -o /dev/null --data '{"username": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api authentication/setup/ --data '{"setup": [{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "blogTitle": "My blog"}]}' >/dev/null
  login
  src=$(web ghost/api/admin/images/upload/ -F "file=@$image;type=image/png;filename=kept.png" -F purpose=image | jq -re '.images[0].url')
  api "posts/?source=html" --data "{\"posts\": [{\"title\": \"Kept post\", \"slug\": \"kept-post\", \"status\": \"published\", \"feature_image\": \"$src\", \"html\": \"<p>Kept text</p>\"}]}" >/dev/null
  ;;
verify)
  login
  post=$(api "posts/slug/kept-post/?formats=html") || { echo "the post is gone" >&2; exit 1; }
  echo "$post" | jq -e '.posts[0] | .title == "Kept post" and .status == "published" and (.html | contains("Kept text"))' >/dev/null || { echo "the post lost its text" >&2; exit 1; }
  src=$(echo "$post" | jq -r '.posts[0].feature_image')
  web "${src#https://app.example.com/}" | cmp -s - "$image" || { echo "its image is gone" >&2; exit 1; }
  ;;
esac
