#!/bin/sh
# The first setup, then a note with a label and an attached file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: ${token:-}" -H "Content-Type: application/json" "$url/etapi/$path" "$@"
}
login() {
  token=$(api auth/login --data '{"password": "Kept-by-Deplo-2026"}' | jq -re .authToken) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  curl -fsS -m 120 -o /dev/null -X POST "$url/api/setup/new-document?skipDemoDb"
  curl -fsS -m 60 -o /dev/null "$url/set-password" -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026
  login
  note=$(api create-note --data '{"parentNoteId": "root", "title": "Kept note", "type": "text", "content": "<p>Kept text</p>"}' | jq -re .note.noteId)
  api attributes --data "{\"noteId\": \"$note\", \"type\": \"label\", \"name\": \"kept\", \"value\": \"Kept label\"}" >/dev/null
  api attachments --data "{\"ownerId\": \"$note\", \"role\": \"file\", \"mime\": \"text/plain\", \"title\": \"kept.txt\", \"position\": 10, \"content\": \"Kept file\"}" >/dev/null
  ;;
verify)
  login
  note=$(api "notes?search=%23kept" | jq -re '.results[] | select(.title == "Kept note" and any(.attributes[]; .name == "kept" and .value == "Kept label")) | .noteId') || { echo "the note is gone" >&2; exit 1; }
  api "notes/$note/content" | grep -q "Kept text" || { echo "the note lost its text" >&2; exit 1; }
  file=$(api "notes/$note/attachments" | jq -re '.[] | select(.title == "kept.txt") | .attachmentId') || { echo "the attachment is gone" >&2; exit 1; }
  [ "$(api "attachments/$file/content")" = "Kept file" ] || { echo "the attachment lost its content" >&2; exit 1; }
  ;;
esac
