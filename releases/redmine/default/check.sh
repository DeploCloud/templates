#!/bin/sh
# A project, an issue with an attached file and the admin's own API key, through the app's own API.
set -eu
url=$2
password=$(docker inspect "$3-redmine-init-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ADMIN_PASSWORD=//p')
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/$path" "$@"
}
token() { web "$1" | grep -o 'name="csrf-token" content="[^"]*"' | cut -d '"' -f 4; }
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/$path" "$@"
}
case $1 in
seed)
  token=$(token login)
  web login -o /dev/null -d username=admin --data-urlencode "password=$password" --data-urlencode "authenticity_token=$token"
  token=$(token "settings?tab=api")
  web "settings/edit?tab=api" -o /dev/null -d "settings[rest_api_enabled]=1" --data-urlencode "authenticity_token=$token"
  key=$(api users/current.json | jq -re .user.api_key)
  project=$(api projects.json --json "{\"project\": {\"name\": \"Kept project\", \"identifier\": \"kept\", \"description\": \"$key\"}}" | jq -re .project.id)
  file=$(printf 'Kept file' | api "uploads.json?filename=kept.txt" -H "Content-Type: application/octet-stream" --data-binary @- | jq -re .upload.token)
  api issues.json --json "{\"issue\": {\"project_id\": $project, \"subject\": \"Kept issue\", \"description\": \"Kept text\", \"uploads\": [{\"token\": \"$file\", \"filename\": \"kept.txt\", \"content_type\": \"text/plain\"}]}}" >/dev/null
  ;;
verify)
  key=$(api users/current.json | jq -re .user.api_key) || { echo "cannot log in" >&2; exit 1; }
  api projects/kept.json | jq -e --arg key "$key" '.project.name == "Kept project" and .project.description == $key' >/dev/null || { echo "the project is gone or the API key is another one" >&2; exit 1; }
  id=$(api "issues.json?project_id=kept" | jq -re '.issues[] | select(.subject == "Kept issue" and .description == "Kept text") | .id') || { echo "the issue is gone" >&2; exit 1; }
  file=$(api "issues/$id.json?include=attachments" | jq -re '.issue.attachments[] | select(.filename == "kept.txt") | .id') || { echo "its file is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -H "X-Redmine-API-Key: $key" "$url/attachments/download/$file/kept.txt")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
