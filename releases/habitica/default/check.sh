#!/bin/sh
# An account with a habit it has scored and a to-do, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "X-Forwarded-Proto: https" -H "x-client: kept-check" -H "x-api-user: ${user:-}" -H "x-api-key: ${key:-}" -H "Content-Type: application/json" "$url/api/v3/$path" "$@"
}
case $1 in
seed)
  answer=$(api user/auth/local/register --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "confirmPassword": "Kept-by-Deplo-2026"}') || { echo "cannot sign up: $answer" >&2; exit 1; }
  user=$(echo "$answer" | jq -re '.data.id // .data._id')
  key=$(echo "$answer" | jq -re .data.apiToken)
  habit=$(api tasks/user --data '{"type": "habit", "text": "Kept habit", "up": true, "down": false}' | jq -re .data.id)
  api "tasks/$habit/score/up" -X POST --data '{}' >/dev/null
  # The note holds the account's API token, which other tools sign in with.
  api tasks/user --data "{\"type\": \"todo\", \"text\": \"Kept to-do\", \"notes\": \"$key\", \"checklist\": [{\"text\": \"Kept step\", \"completed\": true}]}" >/dev/null
  ;;
verify)
  answer=$(api user/auth/local/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  user=$(echo "$answer" | jq -re .data.id)
  key=$(echo "$answer" | jq -re .data.apiToken)
  tasks=$(api tasks/user)
  echo "$tasks" | jq -e 'any(.data[]; .text == "Kept habit" and .counterUp == 1 and .value > 0)' >/dev/null || { echo "the habit or its score is gone" >&2; exit 1; }
  key=$(echo "$tasks" | jq -re '.data[] | select(.text == "Kept to-do" and .checklist[0].text == "Kept step" and .checklist[0].completed) | .notes') || { echo "the to-do is gone" >&2; exit 1; }
  api user | jq -e '.data.stats.exp > 0' >/dev/null || { echo "the earlier API token or the experience is gone" >&2; exit 1; }
  ;;
esac
