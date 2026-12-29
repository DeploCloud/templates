#!/bin/sh
# The first admin, a company, and a task with an uploaded file, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Origin: https://app.example.com" "$url/api/$path" "$@"
}
post() { api "$1" -H "Content-Type: application/json" --data "$2"; }
case $1 in
seed)
  post auth/sign-up/email '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  post bootstrap/claim '{}' >/dev/null
  company=$(post companies '{"name": "Kept company"}' | jq -re .id)
  task=$(post "companies/$company/issues" '{"title": "Kept task", "description": "Kept text"}' | jq -re .id)
  printf 'Kept file' | api "companies/$company/issues/$task/attachments" -F "file=@-;type=text/plain;filename=kept.txt" >/dev/null
  ;;
verify)
  post auth/sign-in/email '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  company=$(api companies | jq -re '.[] | select(.name == "Kept company") | .id') || { echo "the company is gone" >&2; exit 1; }
  task=$(api "companies/$company/issues" | jq -re '.[] | select(.title == "Kept task") | .id') || { echo "the task is gone" >&2; exit 1; }
  api "issues/$task" | jq -e '.description == "Kept text"' >/dev/null || { echo "the task lost its text" >&2; exit 1; }
  file=$(api "issues/$task/attachments" | jq -re '.[0].id') || { echo "the attachment is gone" >&2; exit 1; }
  [ "$(api "attachments/$file/content")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
