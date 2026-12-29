#!/bin/sh
# It keeps nothing: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>PhotoCraft" || { echo "the page is not the app's" >&2; exit 1; }
program=$(echo "$page" | grep -o 'photocraft-web[^"'\'' ]*_bg\.wasm' | head -n 1)
[ "$(curl -fsS -m 60 "$2/${program:-none}" | head -c 4 | od -An -tx1 | tr -d ' ')" = 0061736d ] || { echo "its program does not load" >&2; exit 1; }
