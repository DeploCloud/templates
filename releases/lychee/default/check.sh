#!/bin/sh
# An album with a photo and the owner's own style sheet, through the app's own API.
set -eu
url=$2
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() { curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$@"; }
api() {
  path=$1
  shift
  token=$(awk '$6 == "XSRF-TOKEN" { print $7 }' "$jar" | sed 's/%3D/=/g; s/%2B/+/g; s/%2F/\//g')
  web -H "Accept: application/json" -H "X-XSRF-TOKEN: $token" "$url/api/v2/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
if [ "$1" = seed ]; then
  web -o /dev/null "$url/install/admin" -H "Accept: text/html" --data "username=keeper&password=Kept-by-Deplo-2026&password_confirmation=Kept-by-Deplo-2026"
fi
web -o /dev/null -L --max-redirs 0 "$url/" || true
json Auth::login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
photo() { json "Album::photos?album_id=$album" | jq -re '.photos[] | select(.title | startswith("kept")) | .size_variants.original.url'; }
case $1 in
seed)
  album=$(json Album --data '{"parent_id": null, "title": "Kept album"}')
  echo $png | base64 -d >"$jar.png"
  trap 'rm -f "$jar" "$jar.png"' EXIT
  api Photo -F "album_id=$album" -F "file=@$jar.png;filename=kept.png;type=image/png" -F "file_last_modified_time=" -F "file_name=kept.png" -F "uuid_name=" -F "extension=" -F "chunk_number=1" -F "total_chunks=1" >/dev/null
  for _ in $(seq 60); do
    photo >/dev/null && break
    sleep 2
  done
  photo >/dev/null || { echo "the photo never appears" >&2; exit 1; }
  json Settings::setCSS --data '{"css": "/* Kept style */"}' >/dev/null
  ;;
verify)
  album=$(json Albums | jq -re '.albums[] | select(.title == "Kept album") | .id') || { echo "the album is gone" >&2; exit 1; }
  file=$(photo) || { echo "the photo is gone" >&2; exit 1; }
  [ "$(web "$url$(echo "$file" | sed 's|^https*://[^/]*||')" | base64 -w 0)" = "$png" ] || { echo "its file is gone" >&2; exit 1; }
  [ "$(web "$url/dist/user.css")" = "/* Kept style */" ] || { echo "the owner's style sheet is gone" >&2; exit 1; }
  ;;
esac
