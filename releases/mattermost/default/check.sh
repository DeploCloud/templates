#!/bin/sh
# An account, a team, a message with a file and the site's name, through the app's own API.
set -eu
url=$2
headers=$(mktemp)
trap 'rm -f "$headers"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -D "$headers" -H "Authorization: Bearer ${token:-}" "$url/api/v4/$path" "$@"
}
login() {
  api users/login --data '{"login_id": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  token=$(tr -d '\r' <"$headers" | sed -n 's/^[Tt]oken: //p')
}
channel() {
  team=$(api teams/name/kept | jq -re .id) || return 1
  api "teams/$team/channels/name/town-square" | jq -re .id
}
case $1 in
seed)
  api users --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  api teams --data '{"name": "kept", "display_name": "Kept team", "type": "O"}' >/dev/null
  channel=$(channel)
  file=$(printf 'Kept file' | api files -F "channel_id=$channel" -F "files=@-;filename=kept.txt;type=text/plain" | jq -re '.file_infos[0].id')
  api posts --data "{\"channel_id\": \"$channel\", \"message\": \"Kept message\", \"file_ids\": [\"$file\"]}" >/dev/null
  api config/patch -X PUT --data '{"TeamSettings": {"SiteName": "Kept site"}}' >/dev/null
  ;;
verify)
  login
  channel=$(channel) || { echo "the team is gone" >&2; exit 1; }
  file=$(api "channels/$channel/posts" | jq -re '.posts[] | select(.message == "Kept message") | .file_ids[0]') || { echo "the message is gone" >&2; exit 1; }
  [ "$(api "files/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  api "config/client?format=old" | jq -e '.SiteName == "Kept site"' >/dev/null || { echo "the settings are gone" >&2; exit 1; }
  ;;
esac
