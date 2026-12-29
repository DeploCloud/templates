#!/bin/sh
# An account, a note with a picture, and the note pinned in its history, the way the app's own pages do it.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
login() {
  web login -o /dev/null --data-urlencode email=keeper@example.com --data-urlencode password=Kept-by-Deplo-2026
  web me | jq -e '.status == "ok"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  web register -o /dev/null --data-urlencode email=keeper@example.com --data-urlencode password=Kept-by-Deplo-2026
  login
  picture=$(web uploadimage -F "image=@$work/kept.png;type=image/png" | jq -re .link)
  note=$(printf '# Kept note\n\nKept text\n\n![](%s)\n' "$picture" | web new -o /dev/null -w '%{redirect_url}' -H "Content-Type: text/markdown" --data-binary @-)
  web history -o /dev/null --data-urlencode "history=[{\"id\": \"${note##*/}\", \"text\": \"Kept note\", \"time\": 1767323045000, \"tags\": [], \"pinned\": true}]"
  ;;
verify)
  login
  note=$(web history | jq -re '.history[] | select(.text == "Kept note" and .pinned) | .id') || { echo "the note is gone from the history" >&2; exit 1; }
  text=$(web "$note/download") || { echo "the note is gone" >&2; exit 1; }
  echo "$text" | grep -q "Kept text" || { echo "the note lost its text: $text" >&2; exit 1; }
  picture=$(echo "$text" | grep -o 'uploads/[^)]*')
  web "$picture" | cmp -s - "$work/kept.png" || { echo "its picture is gone" >&2; exit 1; }
  ;;
esac
