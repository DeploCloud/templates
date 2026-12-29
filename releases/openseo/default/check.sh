#!/bin/sh
# The first account, and a project with saved keywords, through the API the app's own agents use.
set -eu
# Only looked at when it searches, which this check never does.
[ "$1" != inputs ] || { echo "DATAFORSEO_API_KEY=a2VlcGVyOmtlcHQ="; exit; }
url=$2
auth() {
  path=$1
  shift
  curl -fsS -m 60 -H "Cookie: ${cookie:-}" -H "Host: app.example.com" -H "Origin: https://app.example.com" -H "Content-Type: application/json" "$url/api/auth/$path" "$@"
}
tool() {
  answer=$(curl -fsS -m 60 -H "Host: app.example.com" -H "Authorization: Bearer $key" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" \
    "$url/mcp" --data "{\"jsonrpc\": \"2.0\", \"id\": 1, \"method\": \"tools/call\", \"params\": {\"name\": \"$1\", \"arguments\": $2}}")
  printf '%s\n' "$answer" | sed 's/^data: //' | jq -ce 'select(.result.isError != true) | .result.structuredContent // empty' || { echo "$1: $answer" >&2; return 1; }
}
# Each time a new key for the agent, made by the signed-in user.
login() {
  cookie=$(auth sign-in/email -D - -o /dev/null --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | tr -d '\r' | sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p' | paste -sd ';' -)
  [ -n "$cookie" ] || { echo "cannot log in" >&2; exit 1; }
  key=$(auth api-key/create --data '{"name": "Kept key"}' | jq -re .key) || { echo "it gives no key" >&2; exit 1; }
}
case $1 in
seed)
  auth sign-up/email --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  project=$(tool create_project '{"name": "Kept project", "domain": "example.com"}' | jq -re .project.id)
  tool save_keywords "{\"projectId\": \"$project\", \"keywords\": [\"kept keyword\"], \"tags\": [\"kept\"]}" >/dev/null
  ;;
verify)
  login
  project=$(tool list_projects '{}' | jq -re '.projects[] | select(.name == "Kept project" and .domain == "example.com") | .id') || { echo "the project is gone" >&2; exit 1; }
  tool list_saved_keywords "{\"projectId\": \"$project\"}" | jq -e 'any(.. | objects; .keyword? == "kept keyword" and .tags == ["kept"])' >/dev/null || { echo "the keyword is gone" >&2; exit 1; }
  ;;
esac
