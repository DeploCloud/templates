#!/bin/sh
# Keeps no data: presentations stay in the browser. The page and every file it loads are there.
set -eu
[ "$1" != seed ] || exit 0
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -qi deckcraft || { echo "not the app: $(echo "$page" | head -c 400)" >&2; exit 1; }
files=$(echo "$page" | grep -oE '(src|href)="[^":]+\.(js|css|wasm)"' | cut -d '"' -f 2)
[ -n "$files" ] || { echo "the page loads nothing: $(echo "$page" | head -c 1500)" >&2; exit 1; }
for file in $files; do
  curl -fsS -m 60 -o /dev/null "$2/${file#./}" || { echo "$file is missing" >&2; exit 1; }
done
