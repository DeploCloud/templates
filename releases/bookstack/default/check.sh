#!/bin/sh
# A page with an uploaded image, made in the app's own editor and read back signed in.
set -eu
url=$2
email=$(docker exec "$3-bookstack-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-bookstack-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
image=$(mktemp)
trap 'rm -f "$jar" "$image"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/$path" "$@"
}
token() { web "$1" | sed -n 's/.*name="_token" value="\([^"]*\)".*/\1/p' | head -n 1; }
csrf=$(token login)
web login -o /dev/null --data-urlencode "_token=$csrf" --data-urlencode "email=$email" --data-urlencode "password=$password"
case $1 in
seed)
  csrf=$(token create-book)
  web books -o /dev/null --data-urlencode "_token=$csrf" -d "name=Kept book"
  draft=$(web books/kept-book/create-page -o /dev/null -w '%{redirect_url}')
  id=${draft##*/}
  csrf=$(token "books/kept-book/draft/$id")
  # One white pixel.
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg== | base64 -d >"$image"
  src=$(web images/gallery -H "X-CSRF-TOKEN: $csrf" -H "Accept: application/json" -F "uploaded_to=$id" -F "file=@$image;type=image/png;filename=kept.png" | jq -re .url)
  web "books/kept-book/draft/$id" -o /dev/null --data-urlencode "_token=$csrf" -d "name=Kept page" --data-urlencode "html=<p>Kept text</p><p><img src=\"$src\"></p>"
  ;;
verify)
  page=$(web books/kept-book/page/kept-page) || { echo "the page is gone" >&2; exit 1; }
  echo "$page" | grep -q "Kept text" || { echo "the page lost its text" >&2; exit 1; }
  src=$(echo "$page" | grep -o '/uploads/images/gallery/[^"]*kept\.png' | head -n 1)
  web "${src#/}" | cmp -s -n 8 - "$(printf '\211PNG\r\n\032\n' >"$image"; echo "$image")" || { echo "its image is gone" >&2; exit 1; }
  ;;
esac
