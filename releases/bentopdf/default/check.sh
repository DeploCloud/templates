#!/bin/sh
# It keeps nothing, files stay in the browser: the page, one of its tools and the program they load are all there is.
set -eu
curl -fsS -m 30 "$2/" | grep -q "<title>PDF Tools" || { echo "the page is not the app's" >&2; exit 1; }
page=$(curl -fsS -m 30 "$2/merge-pdf")
script=$(echo "$page" | grep -o '/assets/[^"]*\.js' | head -n 1)
[ -n "$script" ] || { echo "the tool loads no program: $page" >&2; exit 1; }
[ "$(curl -fsS -m 60 "$2$script" | wc -c)" -gt 1000 ] || { echo "its program is missing" >&2; exit 1; }
