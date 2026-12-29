#!/bin/sh
# A project with an uploaded file, a task made from it and its label, through the API of the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-label-studio-1" printenv LABEL_STUDIO_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "Referer: https://app.example.com/" \
    -H "X-CSRFToken: $(awk '$6 == "csrftoken" {print $7}' "$jar")" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  web "$path" -H "Content-Type: application/json" "$@"
}
web user/login/ >/dev/null
web user/login/ -o /dev/null --data-urlencode "csrfmiddlewaretoken=$(awk '$6 == "csrftoken" {print $7}' "$jar")" \
  -d email=admin@example.com --data-urlencode "password=$password" -d persist_session=on
web api/current-user/whoami | jq -e '.email == "admin@example.com"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  project=$(json api/projects/ --data '{"title": "Kept project", "description": "Kept text",
    "label_config": "<View><Text name=\"text\" value=\"$text\"/><Choices name=\"kind\" toName=\"text\"><Choice value=\"Kept\"/><Choice value=\"Other\"/></Choices></View>"}' | jq -re .id)
  printf '[{"text": "Kept task"}]' | web "api/projects/$project/import" -F "file=@-;filename=kept.json;type=application/json" >/dev/null
  for _ in $(seq 30); do
    task=$(web "api/tasks/?project=$project" | jq -re '.tasks[0].id') && break
    sleep 1
  done
  json "api/tasks/$task/annotations/" --data '{"result": [{"from_name": "kind", "to_name": "text", "type": "choices", "value": {"choices": ["Kept"]}}]}' >/dev/null
  ;;
verify)
  project=$(web api/projects/ | jq -re '.results[] | select(.title == "Kept project" and .description == "Kept text") | .id') || { echo "the project is gone" >&2; exit 1; }
  task=$(web "api/tasks/?project=$project&fields=all" | jq -re '.tasks[] | select(.data.text == "Kept task") | .id') || { echo "the task is gone" >&2; exit 1; }
  web "api/tasks/$task/annotations/" | jq -e 'any(.[]; .result[0].value.choices == ["Kept"])' >/dev/null || { echo "its label is gone" >&2; exit 1; }
  file=$(web "api/tasks/$task/" | jq -re .file_upload) || { echo "the task lost its file" >&2; exit 1; }
  web "data/upload/$project/$file" | grep -q "Kept task" || { echo "the file is gone: $file" >&2; exit 1; }
  ;;
esac
