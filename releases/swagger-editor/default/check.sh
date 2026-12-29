#!/bin/sh
# It keeps nothing on the server, only in the visitor's browser: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -qiE "<title>Swagger ?Editor" || { echo "the page is not the app's" >&2; exit 1; }
files=$(echo "$page" | grep -oE '(src|href)="[^":]+\.(js|css)"' | cut -d '"' -f 2)
echo "$files" | grep -q "js$" || { echo "the page loads no program" >&2; exit 1; }
for file in $files; do
  curl -fsS -m 60 -o /dev/null "$2/${file#/}" || { echo "$file does not load" >&2; exit 1; }
done
