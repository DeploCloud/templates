#!/bin/sh
# It keeps nothing: a feed made by its own test route, without the internet, proves that it works.
set -eu
feed=$(curl -fsS -m 60 "$2/test/1?format=json")
echo "$feed" | jq -e '.title == "Test 1" and (.items | length) > 0' >/dev/null || { echo "no feed: $feed" >&2; exit 1; }
