#!/bin/sh
# It keeps nothing: the player and the settings it gives to the browser.
set -eu
page=$(curl -fsS -m 30 "$2/")
script=$(echo "$page" | grep -o 'src="[^"]*/index[^"]*\.js"' | head -n 1 | cut -d '"' -f 2) || { echo "no player in the page: $page" >&2; exit 1; }
[ "$(curl -fsS -m 60 "$2/${script#./}" | wc -c)" -gt 100000 ] || { echo "the player does not load" >&2; exit 1; }
curl -fsS -m 30 "$2/settings.js" | grep -q 'window.ANALYTICS_DISABLED = "true"' || { echo "its settings are missing" >&2; exit 1; }
