#!/bin/sh
# It keeps nothing, diagrams stay in the browser: the page and the program it loads are all there is.
set -eu
page=$(curl -fsS -m 30 "$2/edit")
echo "$page" | grep -q "Mermaid Live Editor</title>" || { echo "the page is not the app's" >&2; exit 1; }
scripts=$(echo "$page" | grep -o '_app/immutable/entry/[^" ]*\.js' | sort -u)
[ -n "$scripts" ] || { echo "the page loads no program" >&2; exit 1; }
for script in $scripts; do
  type=$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$2/$script")
  case $type in *javascript*) ;; *) echo "its program is missing: $script is $type" >&2; exit 1 ;; esac
done
