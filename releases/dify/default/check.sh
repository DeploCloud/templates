#!/bin/sh
# The first setup, an app with an API key, and a knowledge base with an indexed file, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "X-CSRF-Token: $(awk '/csrf_token/ {print $7}' "$jar")" "$url/console/api/$path" "$@"
}
post() { api "$1" -H "Content-Type: application/json" --data "$2"; }
login() {
  post login "{\"email\": \"keeper@example.com\", \"password\": \"$(printf 'Kept-by-Deplo-2026' | base64)\"}" | jq -e '.result == "success"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  post setup '{"email": "keeper@example.com", "name": "Keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  app=$(post apps '{"name": "Kept app", "description": "Kept text", "mode": "workflow"}' | jq -re .id)
  post "apps/$app/api-keys" '{}' >/dev/null
  file=$(printf 'Kept file about bananas' | api "files/upload?source=datasets" -F "file=@-;type=text/plain;filename=kept.txt" | jq -re .id)
  set=$(post datasets/init "{
    \"indexing_technique\": \"economy\", \"doc_form\": \"text_model\", \"doc_language\": \"English\", \"process_rule\": {\"mode\": \"automatic\"},
    \"data_source\": {\"info_list\": {\"data_source_type\": \"upload_file\", \"file_info_list\": {\"file_ids\": [\"$file\"]}}}
  }" | jq -re .dataset.id)
  # The worker indexes the file.
  for _ in $(seq 60); do
    api "datasets/$set/indexing-status" | jq -e '.data[0].indexing_status == "completed"' >/dev/null && exit
    sleep 2
  done
  echo "the file was never indexed" >&2
  exit 1
  ;;
verify)
  login
  app=$(api "apps?page=1&limit=20" | jq -re '.data[] | select(.name == "Kept app" and .description == "Kept text") | .id') || { echo "the app is gone" >&2; exit 1; }
  key=$(api "apps/$app/api-keys" | jq -re '.data[0].token') || { echo "its API key is gone" >&2; exit 1; }
  curl -fsS -m 60 -H "Authorization: Bearer $key" "$url/v1/info" | jq -e '.name == "Kept app"' >/dev/null || { echo "its API key no longer works" >&2; exit 1; }
  set=$(api "datasets?page=1&limit=20" | jq -re '.data[0].id') || { echo "the knowledge base is gone" >&2; exit 1; }
  document=$(api "datasets/$set/documents?page=1&limit=20" | jq -re '.data[] | select(.name == "kept.txt" and .indexing_status == "completed") | .id') ||
    { echo "the document is gone" >&2; exit 1; }
  post "datasets/$set/hit-testing" '{"query": "bananas", "retrieval_model": {"search_method": "keyword_search", "reranking_enable": false, "top_k": 3, "score_threshold_enabled": false}}' |
    jq -e 'any(.records[]; .segment.content | contains("Kept file"))' >/dev/null || { echo "a search no longer finds it" >&2; exit 1; }
  link=$(api "datasets/$set/documents/$document/download" | jq -re .url)
  [ "$(curl -fsS -m 60 "$url/${link#https://app.example.com/}")" = "Kept file about bananas" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
