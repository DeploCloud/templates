#!/bin/sh
# A project with a picture, a task with an attached file, a backup and a provider key, through the app's own API.
set -eu
url=$2
email=$(docker exec "$3-tududi-1" printenv TUDUDI_USER_EMAIL)
password=$(docker exec "$3-tududi-1" printenv TUDUDI_USER_PASSWORD)
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "X-CSRF-Token: ${csrf:-}" "$url/api/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
json() { api "$@" -H "Content-Type: application/json"; }
touch "$work/jar"
jq -n --arg email "$email" --arg password "$password" '{$email, $password}' | json login --data @- | jq -e .user >/dev/null || { echo "cannot log in" >&2; exit 1; }
csrf=$(api csrf-token | jq -re .csrfToken)
case $1 in
seed)
  echo $png | base64 -d >"$work/kept.png"
  image=$(api upload/project-image -F "image=@$work/kept.png;type=image/png" | jq -re .imageUrl)
  project=$(json project --data "{\"name\": \"Kept project\", \"description\": \"Kept text\", \"image_url\": \"$image\"}" | jq -re .uid)
  task=$(json task --data "{\"name\": \"Kept task\", \"note\": \"Kept note\", \"project_uid\": \"$project\"}" | jq -re .uid)
  printf 'Kept file' >"$work/kept.txt"
  api upload/task-attachment -F "taskUid=$task" -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  json profile/ai-settings -X PUT --data '{"ai_api_key": "sk-kept-secret-2026"}' >/dev/null
  api backup/export -X POST >/dev/null
  ;;
verify)
  project=$(api projects | jq -ce '(.projects? // .)[] | select(.name == "Kept project" and .description == "Kept text")') || { echo "the project is gone" >&2; exit 1; }
  image=$(echo "$project" | jq -re .image_url)
  [ "$(api "${image#/api/}" | base64 -w 0)" = $png ] || { echo "its picture is gone" >&2; exit 1; }
  task=$(api tasks | jq -re '.tasks[] | select(.name == "Kept task" and .note == "Kept note") | .uid') || { echo "the task is gone" >&2; exit 1; }
  file=$(api "tasks/$task/attachments" | jq -re '.[] | select(.original_filename == "kept.txt") | .uid') || { echo "the task lost its file" >&2; exit 1; }
  [ "$(api "attachments/$file/download")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  # It decrypts the key to show its end.
  api profile/ai-settings | jq -e '.ai_api_key_last4 == "2026"' >/dev/null || { echo "the provider key is gone" >&2; exit 1; }
  backup=$(api backup/list | jq -re '(.backups? // .)[0].uid') || { echo "the backup is gone" >&2; exit 1; }
  api "backup/$backup/download" | gunzip | jq -e 'any(.data.tasks[]; .name == "Kept task")' >/dev/null || { echo "the backup lost its content" >&2; exit 1; }
  ;;
esac
