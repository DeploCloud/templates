#!/bin/sh
# A published dataset with an answered record, found again by the search, a user who sees it, and a webhook with its secret.
set -eu
url=$2
login() {
  token=$(curl -fsS -m 30 "$url/api/v1/token" --data-urlencode "username=$1" --data-urlencode "password=$2" | jq -re .access_token) || { echo "cannot log in as $1" >&2; exit 1; }
}
api() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/api/v1/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
login admin "$(docker exec "$3-argilla-1" printenv PASSWORD)"
case $1 in
seed)
  workspace=$(api workspaces --data '{"name": "kept"}' | jq -re .id)
  keeper=$(api users --data '{"first_name": "Keeper", "username": "keeper", "role": "annotator", "password": "Kept-by-Deplo-2026"}' | jq -re .id)
  api "workspaces/$workspace/users" --data "{\"user_id\": \"$keeper\"}" >/dev/null
  dataset=$(api datasets --data "{\"name\": \"Kept dataset\", \"guidelines\": \"Kept text\", \"workspace_id\": \"$workspace\"}" | jq -re .id)
  api "datasets/$dataset/fields" --data '{"name": "text", "title": "Text", "required": true, "settings": {"type": "text"}}' >/dev/null
  api "datasets/$dataset/questions" --data '{"name": "answer", "title": "Answer", "required": true, "settings": {"type": "text"}}' >/dev/null
  api "datasets/$dataset/publish" -X PUT >/dev/null
  api "datasets/$dataset/records/bulk" --data "{\"items\": [{\"fields\": {\"text\": \"Kept sentence\"},
    \"responses\": [{\"user_id\": \"$keeper\", \"status\": \"submitted\", \"values\": {\"answer\": {\"value\": \"Kept answer\"}}}]}]}" >/dev/null
  webhook=$(api webhooks --data '{"url": "https://kept.example.com/", "events": ["dataset.deleted"], "description": "Kept"}')
  secret=$(echo "$webhook" | jq -re .secret | sha256sum | cut -c1-64)
  api "webhooks/$(echo "$webhook" | jq -re .id)" -X PATCH --data "{\"description\": \"Kept $secret\"}" >/dev/null
  ;;
verify)
  webhook=$(api webhooks | jq -ce '.items[] | select(.description | startswith("Kept "))') || { echo "the webhook is gone" >&2; exit 1; }
  [ "$(echo "$webhook" | jq -r .description)" = "Kept $(echo "$webhook" | jq -r .secret | sha256sum | cut -c1-64)" ] || { echo "its secret is another" >&2; exit 1; }
  login keeper Kept-by-Deplo-2026
  dataset=$(api me/datasets | jq -re '.items[] | select(.name == "Kept dataset" and .guidelines == "Kept text") | .id') || { echo "the dataset is gone" >&2; exit 1; }
  for _ in $(seq 20); do
    found=$(api "me/datasets/$dataset/records/search?include=responses" --data '{"query": {"text": {"q": "sentence"}}}')
    echo "$found" | jq -e '.items[0].record | .fields.text == "Kept sentence" and .responses[0].values.answer.value == "Kept answer"' >/dev/null && exit
    sleep 1
  done
  echo "the search does not find the record: $found" >&2
  exit 1
  ;;
esac
