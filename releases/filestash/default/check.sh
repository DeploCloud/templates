#!/bin/sh
# The first setup, a file in the local storage and a link that shares it with a password, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" -H "X-Requested-With: XmlHttpRequest" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
home=%2Fapp%2Fdata%2Fstate%2Ffiles
case $1 in
seed)
  # The setup page sends the settings it was given back, with the password's hash and the storage to use.
  json admin/api/config | jq -c '.result | walk(if type == "object" and has("type") and has("value") then .value else . end) |
    .auth.admin = "$2b$10$XQ.zS9lfRM1iCKcmOx2hFu1hkQ2WvGknQXU3IcfhQo16ZJUcjT5Zm" | .connections = [{"type": "local", "label": "Kept storage"}]' |
    json admin/api/config --data @- >/dev/null
  ;;
esac
json admin/api/session --data '{"password": "Kept-by-Deplo-2026"}' | jq -e '.status == "ok"' >/dev/null || { echo "the administrator cannot log in" >&2; exit 1; }
json api/config | jq -e 'any(.result.connections[]; .label == "Kept storage")' >/dev/null || { echo "the storage is gone from the settings" >&2; exit 1; }
json api/session --data '{"type": "local", "password": "Kept-by-Deplo-2026", "path": ""}' | jq -e '.status == "ok"' >/dev/null || { echo "cannot open the storage" >&2; exit 1; }
case $1 in
seed)
  api "api/files/mkdir?path=$home%2Fkept%2F" -X POST | jq -e '.status == "ok"' >/dev/null
  api "api/files/cat?path=$home%2Fkept%2Fkept.txt" --data-binary "Kept file" | jq -e '.status == "ok"' >/dev/null
  json api/share/keptlink -X PUT --data '{"path": "/app/data/state/files/kept/", "can_read": true, "password": "Kept-link-2026"}' | jq -e '.status == "ok"' >/dev/null
  ;;
verify)
  [ "$(api "api/files/cat?path=$home%2Fkept%2Fkept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  : >"$jar"
  json api/share/keptlink/proof --data '{"type": "password", "value": "Kept-link-2026"}' | jq -e '.status == "ok"' >/dev/null || { echo "the shared link is gone" >&2; exit 1; }
  # The link holds the storage's password, which only the app's own key opens.
  [ "$(api "api/files/cat?path=%2Fkept.txt&share=keptlink")" = "Kept file" ] || { echo "the shared link does not open" >&2; exit 1; }
  ;;
esac
