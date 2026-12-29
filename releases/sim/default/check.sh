#!/bin/sh
# An account with a workspace, a workflow, a table, a file and a stored secret, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() { api auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  api auth/sign-up/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "name": "Keeper"}' >/dev/null
  login
  space=$(api workspaces --data '{"name": "Kept workspace"}' | jq -re .workspace.id)
  api workflows --data "{\"name\": \"Kept workflow\", \"description\": \"Kept text\", \"workspaceId\": \"$space\"}" >/dev/null
  table=$(api table --data "{\"name\": \"kept_table\", \"workspaceId\": \"$space\", \"schema\": {\"columns\": [{\"name\": \"kept\", \"type\": \"string\"}]}}" | jq -re '(.data // .).table.id')
  api "table/$table/rows" --data "{\"workspaceId\": \"$space\", \"data\": {\"kept\": \"Kept row\"}}" >/dev/null
  api "workspaces/$space/files" --data '{"name": "kept.txt", "contentType": "text/plain", "content": "Kept file"}' >/dev/null
  api environment --data '{"variables": {"KEPT_KEY": "kept-secret"}}' >/dev/null
  ;;
verify)
  login
  space=$(api workspaces | jq -re '.workspaces[] | select(.name == "Kept workspace") | .id') || { echo "the workspace is gone" >&2; exit 1; }
  api "workflows?workspaceId=$space" | jq -e '.data[] | select(.name == "Kept workflow" and .description == "Kept text")' >/dev/null || { echo "the workflow is gone" >&2; exit 1; }
  table=$(api "table?workspaceId=$space" | jq -re '(.data // .).tables[] | select(.name == "kept_table") | .id') || { echo "the table is gone" >&2; exit 1; }
  api "table/$table/rows?workspaceId=$space" | grep -q "Kept row" || { echo "the row is gone" >&2; exit 1; }
  file=$(api "workspaces/$space/files" | jq -re '.files[] | select(.name == "kept.txt") | .id') || { echo "the file is gone" >&2; exit 1; }
  file=$(api "workspaces/$space/files/$file/download" -X POST | jq -re .downloadUrl)
  [ "$(api "${file#*/api/}")" = "Kept file" ] || { echo "the file lost its content: $file" >&2; exit 1; }
  api environment | jq -e '.data.KEPT_KEY.value == "kept-secret"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
