#!/bin/sh
# It keeps nothing, songs stay on the user's device: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -qi "<title>[^<]*SoundCraft" || { echo "the page is not the app's: $page" >&2; exit 1; }
program=$(echo "$page" | grep -o 'soundcraft-web[^"'\'' ]*\.wasm' | head -n 1)
[ -n "$program" ] || { echo "the page loads no program: $page" >&2; exit 1; }
[ "$(curl -fsS -m 60 "$2/$program" | head -c 4 | od -An -tx1 | tr -d ' ')" = 0061736d ] || { echo "its program does not load" >&2; exit 1; }
