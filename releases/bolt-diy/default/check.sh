#!/bin/sh
# It keeps nothing, chats and keys stay in the browser: the page, the program it loads and the list of models are all there is.
set -eu
url=$2
get() { curl -fsS -m 60 -H "Host: app.example.com" "$url$1"; }
page=$(get /)
case $page in *"<title>Bolt"*) ;; *) echo "the page is not the app's" >&2; exit 1 ;; esac
program=$(echo "$page" | grep -o '/assets/entry\.client-[^"]*\.js' | head -n 1)
[ -n "$program" ] || { echo "the page loads no program" >&2; exit 1; }
get "$program" | grep -q hydrat || { echo "its program does not load: $program" >&2; exit 1; }
get /api/models | jq -e '.providers | any(.name == "Anthropic")' >/dev/null || { echo "it lists no models" >&2; exit 1; }
