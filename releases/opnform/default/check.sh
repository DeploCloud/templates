#!/bin/sh
# An account with a form, and an answer to it with a file, through the app's own API.
set -eu
url=$2
call() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Accept: application/json" -H "Authorization: Bearer ${token:-}" "$url$path" "$@"
}
json() { call "$@" -H "Content-Type: application/json"; }
answers() { json "/api/open/forms/$form/submissions" | jq -ce '[.data[].data | select(.["kept-text"] == "Kept answer")][0]'; }
if [ "$1" = seed ]; then
  json /api/register --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "password_confirmation": "Kept-by-Deplo-2026", "hear_about_us": "other"}' >/dev/null
fi
token=$(json /api/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
workspace=$(json /api/open/workspaces | jq -re '.[0].id')
case $1 in
seed)
  made=$(json /api/open/forms --data "{\"workspace_id\": $workspace, \"title\": \"Kept form\", \"visibility\": \"public\", \"language\": \"en\", \"theme\": \"default\", \"presentation_style\": \"classic\", \"width\": \"centered\",
    \"size\": \"md\", \"border_radius\": \"small\", \"dark_mode\": \"auto\", \"color\": \"#3B82F6\", \"uppercase_labels\": false, \"no_branding\": false, \"transparent_background\": false,
    \"properties\": [{\"id\": \"kept-text\", \"name\": \"Words\", \"type\": \"text\"}, {\"id\": \"kept-file\", \"name\": \"File\", \"type\": \"files\"}]}")
  form=$(echo "$made" | jq -re .form.id)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  echo "Kept file" >"$file"
  uuid=$(call /api/upload-file -F "file=@$file;filename=kept.txt;type=text/plain" | jq -re .uuid)
  json "/api/forms/$(echo "$made" | jq -re .form.slug)/answer" --data "{\"kept-text\": \"Kept answer\", \"kept-file\": [\"kept_$uuid.txt\"]}" >/dev/null
  for _ in $(seq 60); do
    answers >/dev/null && break
    sleep 2
  done
  answers >/dev/null || { echo "the answer never arrives" >&2; exit 1; }
  ;;
verify)
  form=$(json "/api/open/workspaces/$workspace/forms?per_page=100" | jq -re '.data[] | select(.title == "Kept form") | .id') || { echo "the form is gone" >&2; exit 1; }
  answer=$(answers) || { echo "the answer is gone" >&2; exit 1; }
  file=$(echo "$answer" | jq -re '.["kept-file"][0].file_url' | sed 's|^https*://[^/]*||')
  [ "$(call "$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
