#!/bin/sh
# The first account, a project with a task and a comment, and the secret of a notification.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "X-Forwarded-Proto: https" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  api auth/sign-up/email --data '{"name": "Kept keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  workspace=$(api auth/organization/create --data '{"name": "Kept team", "slug": "kept"}' | jq -re .id)
  project=$(api project --data "{\"name\": \"Kept project\", \"workspaceId\": \"$workspace\", \"icon\": \"Layout\", \"slug\": \"KEPT\"}" | jq -re .id)
  task=$(api "task/$project" --data '{"title": "Kept task", "description": "Kept text", "priority": "high", "status": "to-do"}' | jq -re .id)
  api "comment/$task" --data '{"content": "Kept comment"}' >/dev/null
  api notification-preferences -X PUT --data '{"webhookEnabled": true, "webhookUrl": "https://203.0.113.10/hook", "webhookSecret": "Kept-by-Deplo-2026"}' >/dev/null
  ;;
verify)
  api auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  workspace=$(api auth/organization/list | jq -re '.[] | select(.name == "Kept team") | .id') || { echo "the workspace is gone" >&2; exit 1; }
  project=$(api "project?workspaceId=$workspace" | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  task=$(api "task/tasks/$project" | jq -re '[.. | objects | select(.title? == "Kept task" and .priority? == "high")][0].id') || { echo "the task is gone" >&2; exit 1; }
  api "task/$task" | jq -e '.description == "Kept text"' >/dev/null || { echo "the task lost its text" >&2; exit 1; }
  api "comment/$task" | jq -e '.[] | select(.content == "Kept comment")' >/dev/null || { echo "the comment is gone" >&2; exit 1; }
  # The app shows only the ends of the secret, which it has to decrypt for that.
  api notification-preferences | jq -e '.maskedWebhookSecret | startswith("Kept") and endswith("2026")' >/dev/null || { echo "the notification lost its secret" >&2; exit 1; }
  ;;
esac
