#!/bin/sh
# An account with a flow, a table with a record and a secret variable, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() {
  for _ in $(seq 30); do
    answer=$(api "authentication/$1" --data "$2") && break
    sleep 3
  done
  token=$(echo "$answer" | jq -re .token) || { echo "cannot log in: $answer" >&2; exit 1; }
  project=$(echo "$answer" | jq -re .projectId) || { echo "no project: $answer" >&2; exit 1; }
}
case $1 in
seed)
  login sign-up '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "firstName": "Keeper", "lastName": "Keeper", "trackEvents": false, "newsLetter": false}'
  api flows --data "{\"projectId\": \"$project\", \"displayName\": \"Kept flow\"}" >/dev/null
  table=$(api tables --data "{\"projectId\": \"$project\", \"name\": \"Kept table\"}" | jq -re .id)
  field=$(api fields --data "{\"tableId\": \"$table\", \"name\": \"Kept field\", \"type\": \"TEXT\"}" | jq -re .id)
  api records --data "{\"tableId\": \"$table\", \"records\": [[{\"fieldId\": \"$field\", \"value\": \"Kept text\"}]]}" >/dev/null
  api variables --data "{\"projectId\": \"$project\", \"name\": \"KEPT_KEY\", \"value\": \"kept-secret\"}" >/dev/null
  ;;
verify)
  login sign-in '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  api "flows?projectId=$project" | jq -e 'any(.data[]; .version.displayName == "Kept flow")' >/dev/null || { echo "the flow is gone" >&2; exit 1; }
  table=$(api "tables?projectId=$project" | jq -re '.data[] | select(.name == "Kept table") | .id') || { echo "the table is gone" >&2; exit 1; }
  api "records?tableId=$table" | jq -e '[.. | strings] | index("Kept text") != null' >/dev/null || { echo "the record is gone" >&2; exit 1; }
  variable=$(api "variables?projectId=$project" | jq -re '.data[] | select(.name == "KEPT_KEY") | .id') || { echo "the variable is gone" >&2; exit 1; }
  api "variables/$variable/reveal" --data '{}' | jq -e '.value == "kept-secret"' >/dev/null || { echo "the secret changed" >&2; exit 1; }
  ;;
esac
