#!/bin/sh
# It keeps nothing, workbooks stay on the user's device: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -qi "<title>[^<]*GridCraft" || { echo "the page is not the app's: $page" >&2; exit 1; }
script=$(echo "$page" | grep -o 'gridcraft-web-[^"'"'"']*\.js' | head -n 1)
program=$(echo "$page" | grep -o 'gridcraft-web-[^"'"'"']*\.wasm' | head -n 1)
[ -n "$script" ] && [ -n "$program" ] || { echo "the page loads no program: $page" >&2; exit 1; }
curl -fsS -m 30 "$2/$script" | grep -q "wasm" || { echo "its script does not load" >&2; exit 1; }
[ "$(curl -fsS -m 60 "$2/$program" | head -c 4 | od -An -tx1 | tr -d ' ')" = 0061736d ] || { echo "its program does not load" >&2; exit 1; }
