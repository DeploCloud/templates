#!/bin/sh
# It keeps nothing, a card is made in the browser: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>WiFi Card</title>" || { echo "the page is not the app's" >&2; exit 1; }
script=$(echo "$page" | sed -n 's/.*<script[^>]*src="\([^"]*\)".*/\1/p' | head -n 1)
curl -fsS -m 30 "$2$script" | grep -q "WIFI:" || { echo "its program is missing" >&2; exit 1; }
