#!/bin/sh
# It keeps nothing, diagrams stay on the device: the page, the program it loads and the address it was given are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>Flowchart Maker" || { echo "the page is not the app's: $(echo "$page" | head -c 2000)" >&2; exit 1; }
curl -fsS -m 60 "$2/js/app.min.js" | grep -q "mxGraph" || { echo "its program is missing" >&2; exit 1; }
curl -fsS -m 30 "$2/js/PreConfig.js" | grep -q "https://app.example.com" || { echo "it does not know its address" >&2; exit 1; }
