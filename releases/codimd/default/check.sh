#!/bin/sh
# An account and its note with an uploaded picture, the way the editor sends them.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
login() {
  web login -o /dev/null -d email=keeper@example.com -d password=Kept-by-Deplo-2026
  web me | jq -e '.status == "ok"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' | base64 -d >"$work/kept.png"
touch "$work/jar"
case $1 in
seed)
  web register -o /dev/null -d email=keeper@example.com -d password=Kept-by-Deplo-2026
  login
  picture=$(web uploadimage -F "image=@$work/kept.png;type=image/png" | jq -re .link)
  id=$(web new -o /dev/null -w '%{redirect_url}')
  # The content sent here also gives the note its title.
  jq -n --arg picture "$picture" '{content: "# Kept note\n\nKept text\n\n![](\($picture))\n"}' >"$work/note.json"
  web "api/notes/${id##*/}" -o /dev/null -X PUT -H "Content-Type: application/json" --data "@$work/note.json"
  ;;
verify)
  login
  id=$(web api/notes/myNotes | jq -re '.myNotes[] | select(.text == "Kept note") | .id') || { echo "the note is gone" >&2; exit 1; }
  web "$id/download" >"$work/kept.md"
  grep -q "Kept text" "$work/kept.md" || { echo "the note lost its text" >&2; exit 1; }
  picture=$(sed -n 's|.*(https://app.example.com/\(uploads/[^)]*\)).*|\1|p' "$work/kept.md")
  web "$picture" | cmp -s - "$work/kept.png" || { echo "its picture is gone" >&2; exit 1; }
  ;;
esac
