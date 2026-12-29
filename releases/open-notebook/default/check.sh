#!/bin/sh
# A notebook with a note, an uploaded file and a provider key, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-open-notebook-1" printenv OPEN_NOTEBOOK_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $password" "$url/api/$path" "$@"
}
post() { api "$1" -H "Content-Type: application/json" --data "$2"; }
# The page answers before the API does.
for _ in $(seq 30); do
  api notebooks >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  id=$(post notebooks '{"name": "Kept notebook", "description": "Kept text"}' | jq -re .id)
  post notes "{\"title\": \"Kept note\", \"content\": \"Kept text\", \"notebook_id\": \"$id\"}" >/dev/null
  post credentials '{"name": "Kept key", "provider": "openai", "modalities": ["language"], "api_key": "kept-secret"}' >/dev/null
  source=$(printf 'Kept file' | api sources -F type=upload -F "notebooks=[\"$id\"]" -F "title=Kept source" -F async_processing=true -F "file=@-;type=text/plain;filename=kept.txt" | jq -re .id)
  # The worker reads the file.
  for _ in $(seq 60); do
    api "sources/$source" | jq -e '.full_text // "" | contains("Kept file")' >/dev/null && exit
    sleep 2
  done
  echo "the file was never read" >&2
  exit 1
  ;;
verify)
  id=$(api notebooks | jq -re '.[] | select(.name == "Kept notebook" and .description == "Kept text") | .id') || { echo "the notebook is gone" >&2; exit 1; }
  note=$(api "notes?notebook_id=$id" | jq -re '.[] | select(.title == "Kept note") | .id') || { echo "the note is gone" >&2; exit 1; }
  api "notes/$note" | jq -e '.content == "Kept text"' >/dev/null || { echo "the note lost its text" >&2; exit 1; }
  api credentials | jq -e 'any(.[]; .name == "Kept key" and .has_api_key and .decryption_error == null)' >/dev/null || { echo "the provider key is gone" >&2; exit 1; }
  source=$(api "sources?notebook_id=$id" | jq -re '.[] | select(.title == "Kept source") | .id') || { echo "the source is gone" >&2; exit 1; }
  api "sources/$source" | jq -e '.full_text | contains("Kept file")' >/dev/null || { echo "the source lost its text" >&2; exit 1; }
  [ "$(api "sources/$source/download")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
