#!/bin/sh
# It keeps nothing, files stay in the browser: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -qi "<title>Omni *Tools" || { echo "the page is not the app's: $page" >&2; exit 1; }
script=$(echo "$page" | grep -o '/assets/index-[^"]*\.js' | head -n 1)
curl -fsS -m 30 "$2$script" | grep -qi "omni-\?tools" || { echo "its program is missing" >&2; exit 1; }
