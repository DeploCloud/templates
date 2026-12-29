#!/bin/sh
# Nothing to seed: chats live in the browser and the app has no volume. The page and its own API answer.
set -eu
url=$2
[ "$1" = verify ] || exit 0
curl -fsS -m 30 "$url/" | grep -q "<title>NextChat" || { echo "the page is gone" >&2; exit 1; }
curl -fsS -m 30 "$url/api/config" | jq -e 'has("needCode")' >/dev/null || { echo "its API does not answer" >&2; exit 1; }
