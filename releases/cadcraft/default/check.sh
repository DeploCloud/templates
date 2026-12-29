#!/bin/sh
# It keeps nothing on the server, only in the visitor's browser: the page and the program it loads, whole, are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>CADCraft</title>" || { echo "the page is not the app's" >&2; exit 1; }
echo "$page" | grep -oE 'href="[^"]*"[^>]*integrity="sha384-[^"]*"' | sed 's/href="\.\/\([^"]*\)".*integrity="sha384-\([^"]*\)"/\1 \2/' | {
  count=0
  while read -r file sum; do
    [ "$(curl -fsS -m 60 "$2/$file" | openssl dgst -sha384 -binary | base64 -w 0)" = "$sum" ] || { echo "$file does not load" >&2; exit 1; }
    count=$((count + 1))
  done
  [ "$count" -ge 3 ] || { echo "its program is not on the page" >&2; exit 1; }
}
