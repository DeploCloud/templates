#!/bin/sh
# It keeps nothing, diagrams stay in the browser: the page, its settings and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>ChartDB" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 30 "$2/config.js" | grep -q 'DISABLE_ANALYTICS: "true"' || { echo "its settings are gone" >&2; exit 1; }
script=$(echo "$page" | grep -o '/assets/index-[^"]*\.js' | head -n 1)
curl -fsS -m 60 "$2$script" | grep -q "chartdb" || { echo "its program is missing" >&2; exit 1; }
