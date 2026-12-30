#!/bin/sh
# An account, a project with a work item and a page, and a file attached to it. The file holds the account's API key and the
# secret of the project's webhook, which the app keeps encrypted.
set -eu
url=$2/api
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -b "$work/jar" -c "$work/jar" -H "Origin: https://app.example.com" "$url/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
project() { api projects | jq -re '.[] | select(.key == "KEPT" and .name == "Kept project") | .ref'; }
touch "$work/jar"
case $1 in
seed)
  json api/auth/sign-up/email --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  team=$(api teams | jq -re '.[0].id')
  json "teams/$team/projects" --data '{"key": "KEPT", "name": "Kept project"}' >/dev/null
  project=$(project)
  column=$(api "projects/$project" | jq -re '.columns[0].id')
  issue=$(json "projects/$project/issues" --data "{\"columnId\": $column, \"title\": \"Kept item\", \"description\": \"Kept text\"}" | jq -re .id)
  json "projects/$project/documents" --data '{"title": "Kept page", "content": "Kept words"}' >/dev/null
  json api/auth/api-key/create --data '{"name": "Kept key"}' | jq -re .key >"$work/kept.txt"
  api "projects/$project/settings/git" | jq -re .secret >>"$work/kept.txt"
  api "issues/$issue/attachments" -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  json api/auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  project=$(project) || { echo "the project is gone" >&2; exit 1; }
  issue=$(api "projects/$project/issues/1" | jq -re 'select(.title == "Kept item" and .description == "Kept text") | .id') || { echo "the work item is gone" >&2; exit 1; }
  page=$(api "projects/$project/documents" | jq -re '.[] | select(.title == "Kept page") | .id') || { echo "the page is gone" >&2; exit 1; }
  api "documents/$page" | jq -re .content | grep -q "Kept words" || { echo "the page is empty" >&2; exit 1; }
  file=$(api "issues/$issue/attachments" | jq -re '.[] | select(.filename == "kept.txt") | .url') || { echo "the attachment is gone" >&2; exit 1; }
  api "${file#/}" -o "$work/kept.txt" || { echo "its file is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "x-api-key: $(sed -n 1p "$work/kept.txt")" "$url/projects" | jq -e 'any(.[]; .key == "KEPT")' >/dev/null || { echo "the API key is gone" >&2; exit 1; }
  [ "$(api "projects/$project/settings/git" | jq -re .secret)" = "$(sed -n 2p "$work/kept.txt")" ] || { echo "the webhook's secret is gone" >&2; exit 1; }
  ;;
esac
