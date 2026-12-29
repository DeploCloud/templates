#!/bin/sh
# The admin account, a stored mail password, and a workspace with a project, a work item and its attachment, through the app's own API.
set -eu
url=$2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$tmp/jar" -c "$tmp/jar" -H "X-Forwarded-Proto: https" -H "Origin: https://app.example.com" "$url/$path" "$@"
}
send() { api "$1" -H "Content-Type: application/json" --data "$2"; }
form() {
  path=$1
  shift
  csrf=$(api auth/get-csrf-token/ | jq -re .csrf_token)
  api "$path" -o /dev/null -H "X-CSRFToken: $csrf" -d email=keeper@example.com -d password=Kept-by-Deplo-2026 "$@"
}
login() {
  form auth/sign-in/
  api api/users/me/ 2>/dev/null | jq -e '.email == "keeper@example.com"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
# The migrations and the bucket come before the first answer.
for _ in $(seq 75); do
  api api/instances/ >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  form api/instances/admins/sign-up/ -d first_name=Keeper -d company_name=Kept -d is_telemetry_enabled=False
  api api/instances/configurations/ -X PATCH -H "Content-Type: application/json" --data '{"EMAIL_HOST_PASSWORD": "Kept secret"}' >/dev/null
  login
  send api/workspaces/ '{"name": "Kept workspace", "slug": "kept", "organization_size": "Just myself"}' >/dev/null
  project=$(send api/workspaces/kept/projects/ '{"name": "Kept project", "identifier": "KEPT", "network": 2}' | jq -re .id)
  item=$(send "api/workspaces/kept/projects/$project/issues/" '{"name": "Kept item", "description_html": "<p>Kept text</p>"}' | jq -re .id)
  printf 'Kept file' >"$tmp/kept.txt"
  files=api/assets/v2/workspaces/kept/projects/$project/issues/$item/attachments/
  upload=$(send "$files" '{"name": "kept.txt", "type": "text/plain", "size": 9}')
  link=$(echo "$upload" | jq -re .upload_data.url)
  echo "$upload" | jq -r '.upload_data.fields | to_entries[] | "form-string = \"\(.key)=\(.value)\""' |
    curl -fsS -m 60 -o /dev/null -K - -F "file=@$tmp/kept.txt;type=text/plain" "$url/${link#*://*/}"
  api "$files$(echo "$upload" | jq -re .asset_id)/" -X PATCH -H "Content-Type: application/json" --data '{}'
  ;;
verify)
  login
  api api/users/me/workspaces/ | jq -e 'any(.[]; .slug == "kept" and .name == "Kept workspace")' >/dev/null || { echo "the workspace is gone" >&2; exit 1; }
  project=$(api api/workspaces/kept/projects/ | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  item=$(api "api/workspaces/kept/projects/$project/issues/" | jq -re '.results[] | select(.name == "Kept item") | .id') || { echo "the work item is gone" >&2; exit 1; }
  api "api/workspaces/kept/projects/$project/issues/$item/" | jq -e '.description_html | contains("Kept text")' >/dev/null || { echo "its description is gone" >&2; exit 1; }
  file=$(api "api/assets/v2/workspaces/kept/projects/$project/issues/$item/attachments/" | jq -re '.[] | select(.attributes.name == "kept.txt") | .asset_url') ||
    { echo "the attachment is gone" >&2; exit 1; }
  link=$(api "${file#/}" -o /dev/null -w '%{redirect_url}')
  [ "$(curl -fsS -m 60 "$url/${link#*://*/}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  form api/instances/admins/sign-in/
  api api/instances/configurations/ | jq -e 'any(.[]; .key == "EMAIL_HOST_PASSWORD" and .value == "Kept secret")' >/dev/null || { echo "the mail password is gone" >&2; exit 1; }
  ;;
esac
