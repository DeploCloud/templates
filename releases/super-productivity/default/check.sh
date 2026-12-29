#!/bin/sh
# It keeps nothing, tasks stay in the browser: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -qi "<title>Super Productivity" || { echo "the page is not the app's" >&2; exit 1; }
script=$(echo "$page" | grep -o 'main[-.][^"]*\.js' | head -n 1)
curl -fsS -m 30 "$2/$script" | grep -q "super-productivity\|superProductivity" || { echo "its program is missing: $page" >&2; exit 1; }
