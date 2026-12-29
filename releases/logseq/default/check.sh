#!/bin/sh
# It keeps nothing, notes stay in the browser: the page and the program it loads are all there is.
set -eu
curl -fsS -m 30 "$2/" | grep -q "<title>Logseq" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 60 "$2/js/main.js" | grep -q 'logseq\.api\.' || { echo "its program does not load" >&2; exit 1; }
