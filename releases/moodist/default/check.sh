#!/bin/sh
# It keeps nothing, the mixes stay in the browser: the page, the program it loads and a sound are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>Moodist" || { echo "the page is not the app's" >&2; exit 1; }
script=$(echo "$page" | grep -oE '/_astro/[^"]*\.js' | head -n 1)
curl -fsS -m 30 "$2$script" -o /dev/null -w '%{content_type}' | grep -q javascript || { echo "its program is missing" >&2; exit 1; }
type=$(curl -fsS -m 30 "$2/sounds/rain/light-rain.mp3" -o /dev/null -w '%{content_type}')
[ "$type" = audio/mpeg ] || { echo "a sound is missing: $type" >&2; exit 1; }
