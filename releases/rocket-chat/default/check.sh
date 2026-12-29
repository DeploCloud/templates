#!/bin/sh
# An account, a channel, a message and an uploaded file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Auth-Token: ${token:-}" -H "X-User-Id: ${user:-}" "$url/api/v1/$path" "$@"
}
post() { api "$1" -H "Content-Type: application/json" --data "$2"; }
login() {
  session=$(post login '{"user": "keeper", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  token=$(echo "$session" | jq -re .data.authToken)
  user=$(echo "$session" | jq -re .data.userId)
}
case $1 in
seed)
  post users.register '{"username": "keeper", "email": "keeper@example.com", "pass": "Kept-by-Deplo-2026", "name": "Keeper"}' >/dev/null
  login
  room=$(post channels.create '{"name": "kept"}' | jq -re .channel._id)
  post chat.postMessage "{\"roomId\": \"$room\", \"text\": \"Kept message\"}" >/dev/null
  file=$(printf 'Kept file' | api "rooms.media/$room" -F "file=@-;type=text/plain;filename=kept.txt" | jq -re .file._id)
  post "rooms.mediaConfirm/$room/$file" '{"msg": "Kept upload"}' >/dev/null
  ;;
verify)
  login
  room=$(api "channels.info?roomName=kept" | jq -re .channel._id) || { echo "the channel is gone" >&2; exit 1; }
  messages=$(api "channels.messages?roomId=$room")
  echo "$messages" | jq -e 'any(.messages[]; .msg == "Kept message" and .u.username == "keeper")' >/dev/null || { echo "the message is gone" >&2; exit 1; }
  path=$(echo "$messages" | jq -re '.messages[] | select(.msg == "Kept upload") | .attachments[0].title_link') || { echo "the upload is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -b "rc_uid=$user; rc_token=$token" "$url$path")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
