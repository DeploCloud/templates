#!/bin/sh
# An account and, in its encrypted database, a note, a document it uploaded and a setting, through the app's own API.
set -eu
[ "$1" != inputs ] || { echo "OPENAI_API_KEY=kept-dummy-key"; exit; }
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 120 -b "$work/jar" -c "$work/jar" -H "X-CSRFToken: ${csrf:-}" "$url/$path" "$@"
}
csrf() { csrf=$(web auth/csrf-token | jq -re .csrf_token); }
touch "$work/jar"
web auth/login -o /dev/null
csrf
case $1 in
seed)
  web auth/register -o /dev/null -d username=keeper -d password=Kept-by-Deplo-2026 -d confirm_password=Kept-by-Deplo-2026 -d acknowledge=true
  csrf
  web notes/api/notes -H "Content-Type: application/json" --data '{"title": "Kept note", "content": "Kept text", "tags": ["kept"]}' >/dev/null
  id=$(web library/api/collections -H "Content-Type: application/json" --data '{"name": "Kept collection", "description": "Kept text", "type": "user_uploads"}' | jq -re .collection.id)
  printf 'Kept file\n' >"$work/kept.txt"
  web "library/api/collections/$id/upload" -F "files=@$work/kept.txt;type=text/plain" >/dev/null
  web settings/api/search.iterations -X PUT -H "Content-Type: application/json" --data '{"value": 4}' >/dev/null
  ;;
verify)
  web auth/login -o /dev/null -d username=keeper -d password=Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }
  csrf
  id=$(web notes/api/notes | jq -re '.notes[] | select(.title == "Kept note") | .id') || { echo "the note is gone" >&2; exit 1; }
  web "notes/api/notes/$id" | jq -e '.note.content == "Kept text"' >/dev/null || { echo "the note lost its text" >&2; exit 1; }
  id=$(web library/api/collections | jq -re '.collections[] | select(.name == "Kept collection") | .id') || { echo "the collection is gone" >&2; exit 1; }
  id=$(web "library/api/collections/$id/documents" | jq -re '.documents[] | select(.filename | startswith("kept")) | .id') || { echo "the document is gone" >&2; exit 1; }
  web "library/api/document/$id/text" | jq -e '.text_content | contains("Kept file")' >/dev/null || { echo "the document lost its text" >&2; exit 1; }
  web settings/api/search.iterations | jq -e '.. | .value? // empty | . == 4' >/dev/null || { echo "the setting is gone: $(web settings/api/search.iterations)" >&2; exit 1; }
  ;;
esac
