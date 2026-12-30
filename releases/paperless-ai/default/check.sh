#!/bin/sh
# The first account, an uploaded document and a note on it that holds the app's own API key, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Requested-With: fetch" "$url/api/$path" "$@"
}
key() { api settings/api-key | jq -re .apiKey; }
case $1 in
seed)
  api setup --json '{"username": "keeper", "password": "Kept-by-Deplo-2026", "force": true, "config": {"archive": {"mode": "builtin"}}}' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file" "$jar"' EXIT
  printf 'Kept text in a kept file' >"$file"
  id=$(api documents/upload -F "title=Kept document" -F skipAnalysis=true -F "file=@$file;type=text/plain;filename=kept.txt" | jq -re '.results[0] | .documentId // .id')
  api "documents/$id/notes" --json "{\"text\": \"Kept $(key)\"}" >/dev/null
  ;;
verify)
  api auth/login --json '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  id=$(api documents | jq -re '[.. | objects | select(.title? == "Kept document") | .id][0] // empty') || { echo "the document is gone" >&2; exit 1; }
  key=$(key)
  api "documents/$id/notes" | jq -e --arg key "$key" 'any(.[]; .. | strings | contains("Kept " + $key))' >/dev/null || { echo "the note is gone or the API key is another one" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -H "X-API-Key: $key" "$url/api/documents/$id/file?original=true")" = "Kept text in a kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
