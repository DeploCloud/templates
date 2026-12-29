#!/bin/sh
# It keeps nothing, messages live on the Matrix server: the page, its settings and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/")
echo "$page" | grep -q "<title>Element" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 30 "$2/config.json" | jq -e '.default_server_config["m.homeserver"].base_url == "https://matrix-client.matrix.org"' >/dev/null ||
  { echo "its settings are gone" >&2; exit 1; }
script=$(echo "$page" | grep -o 'bundles/[^"]*/bundle\.js' | head -n 1)
[ -n "$script" ] && curl -fsS -m 60 "$2/$script" | grep -q "webpack" || { echo "its program does not load" >&2; exit 1; }
