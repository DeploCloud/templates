#!/bin/sh
# The first setup, a room with a message and a file in it, and a bot that reads the room with its key.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Sec-Fetch-Site: same-origin" "$url/$path" "$@"
}
case $1 in
seed)
  web first_run -o /dev/null -F "user[name]=Keeper" -F "user[email_address]=keeper@example.com" -F "user[password]=Kept-by-Deplo-2026"
  room=$(web rooms/opens -o /dev/null -w '%{redirect_url}' -d "room[name]=Kept room")
  room=${room##*/}
  web "rooms/$room/messages" -o /dev/null -H "Accept: text/vnd.turbo-stream.html" -F "message[body]=Kept text" -F "message[client_message_id]=kept-1"
  web "rooms/$room/messages" -o /dev/null -H "Accept: text/vnd.turbo-stream.html" -F "message[attachment]=Kept file;filename=kept.txt;type=text/plain" -F "message[client_message_id]=kept-2"
  web account/bots -o /dev/null -F "user[name]=Kept bot"
  ;;
verify)
  web session -o /dev/null --data-urlencode "email_address=keeper@example.com" -d "password=Kept-by-Deplo-2026" || { echo "cannot log in" >&2; exit 1; }
  bots=$(web account/bots)
  echo "$bots" | grep -q "Kept bot" || { echo "the bot is gone" >&2; exit 1; }
  key=$(echo "$bots" | sed -n 's/.*Bearer \([0-9]*-[A-Za-z0-9]*\).*/\1/p' | head -n 1)
  room=$(web users/me/sidebar | grep 'data-sorted-list-name="Kept room"' | sed -n 's|.*href="/rooms/\([0-9][0-9]*\)".*|\1|p')
  [ -n "$room" ] || { echo "the room is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: Bearer $key" "$url/rooms/$room/bot/messages" | jq -e 'any(.[]; .body.plain_text == "Kept text")' >/dev/null || { echo "the bot does not find the message" >&2; exit 1; }
  file=$(web "rooms/$room/messages" | grep -o '/rails/active_storage/blobs/[^"]*kept\.txt[^"]*' | head -n 1) || { echo "the message lost its file" >&2; exit 1; }
  [ "$(web "${file#/}" -L)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
