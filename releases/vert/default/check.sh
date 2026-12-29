#!/bin/sh
# It keeps nothing, files are converted in the browser: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>VERT" || { echo "the page is not the app's" >&2; exit 1; }
script=$(echo "$page" | grep -o '_app/immutable/entry/app\.[^"]*\.js' | head -n 1)
curl -fsS -m 30 "$2/${script:-none}" | grep -q "import" || { echo "its program is missing" >&2; exit 1; }
