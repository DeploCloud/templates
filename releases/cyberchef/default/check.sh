#!/bin/sh
# It keeps nothing, recipes stay in the browser: the page and the program it loads are all there is.
set -eu
curl -fsS -m 30 "$2/" | grep -q "<title>CyberChef" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 60 "$2/assets/main.js" | grep -q "To Base64" || { echo "its program does not load" >&2; exit 1; }
