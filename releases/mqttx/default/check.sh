#!/bin/sh
# It keeps nothing, connections stay in the visitor's browser: the page and the whole program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>Easy-to-Use Online MQTT Client" || { echo "the page is not the app's" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for file in $(echo "$page" | grep -oE '(src|href)="/[^"]*\.js"' | cut -d '"' -f 2 | sort -u); do
  curl -fsS -m 60 "$2$file" >>"$work/program.js" || { echo "$file does not load" >&2; exit 1; }
done
[ -s "$work/program.js" ] && node --check "$work/program.js" || { echo "its program is broken" >&2; exit 1; }
grep -q clientId "$work/program.js" || { echo "its program is not the client" >&2; exit 1; }
curl -fsS -m 30 -o /dev/null "$2/icons/app.png" || { echo "its pictures do not load" >&2; exit 1; }
