#!/bin/sh
# An account with a project, a task, its comment and its attached file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json="Content-Type: application/json"
case $1 in
seed) api register -H "$json" --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null ;;
esac
token=$(api login -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  project=$(api projects -X PUT -H "$json" --data '{"title": "Kept project"}' | jq -re .id)
  task=$(api "projects/$project/tasks" -X PUT -H "$json" --data '{"title": "Kept task", "description": "Kept text"}' | jq -re .id)
  api "tasks/$task/comments" -X PUT -H "$json" --data '{"comment": "Kept comment"}' >/dev/null
  printf 'Kept file' | api "tasks/$task/attachments" -X PUT -F "files=@-;filename=kept.txt;type=text/plain" | jq -e '.success | length == 1' >/dev/null
  ;;
verify)
  project=$(api projects | jq -re '.[] | select(.title == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  task=$(api "projects/$project/tasks" | jq -re '.[] | select(.title == "Kept task" and .description == "Kept text") | .id') || { echo "the task is gone" >&2; exit 1; }
  api "tasks/$task/comments" | jq -e 'any(.[]; .comment == "Kept comment")' >/dev/null || { echo "its comment is gone" >&2; exit 1; }
  file=$(api "tasks/$task/attachments" | jq -re '.[0].id') || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(api "tasks/$task/attachments/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
