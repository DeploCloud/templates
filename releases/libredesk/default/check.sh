#!/bin/sh
# An inbox with its mail password and a conversation with a file. The check answers as the mail server, which proves the password.
set -eu
url=$2
app=$3-libredesk-1
password=$(docker exec "$app" printenv LIBREDESK_SYSTEM_USER_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar" "$jar".*' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "X-CSRFTOKEN: $(awk '$6 == "csrf_token" { print $7 }' "$jar")" "$url/api/v1/$path" "$@"
}
# Sends one message, with the check as the mail server.
send() {
  docker exec "$app" sh -c 'printf "220 kept\r\n250-kept\r\n250 AUTH PLAIN\r\n235 ok\r\n250 ok\r\n250 ok\r\n354 go\r\n250 ok\r\n" | timeout 60 nc -l -p 2525' >"$jar.mail" &
  sleep 2
  api "$1" -H "Content-Type: application/json" --data "$2" >/dev/null
  wait $! || true
}
jq -n --arg password "$password" '{email: "System", $password}' | api auth/login -H "Content-Type: application/json" --data @- >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  inbox=$(api inboxes -H "Content-Type: application/json" --data '{"name": "Kept inbox", "channel": "email", "enabled": true, "from": "Kept <desk@example.com>", "config": {"auth_type": "password", "from": "Kept <desk@example.com>", "imap": [],
    "smtp": [{"host": "127.0.0.1", "port": 2525, "username": "keeper", "password": "Kept-by-Deplo-2026", "auth_protocol": "plain", "tls_type": "none", "max_conns": 1, "idle_timeout": "3s", "pool_wait_timeout": "5s"}]}}' | jq -re .data.id)
  echo "Kept file" >"$jar.txt"
  file=$(api media -F "files=@$jar.txt;filename=kept.txt;type=text/plain" | jq -re .data.id)
  send conversations "{\"inbox_id\": $inbox, \"contact_email\": \"keeper@example.com\", \"first_name\": \"Keeper\", \"last_name\": \"Kept\",
    \"subject\": \"Kept subject\", \"content\": \"Kept message\", \"initiator\": \"agent\", \"attachments\": [$file]}"
  grep -q "Kept message" "$jar.mail" || { echo "the message is not sent: $(cat "$jar.mail")" >&2; exit 1; }
  ;;
verify)
  found=$(api conversations/all | jq -re '.data.results[] | select((.subject // "") | startswith("Kept subject")) | .uuid') || { echo "the conversation is gone" >&2; exit 1; }
  message=$(api "conversations/$found/messages" | jq -ce '[.data.results[] | select(.content | contains("Kept message"))][0]') || { echo "its message is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -b "$jar" "$url/uploads/$(echo "$message" | jq -r '.attachments[0].uuid')")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  send "conversations/$found/messages" '{"message": "Kept reply", "sender_type": "agent", "to": ["keeper@example.com"]}'
  grep -q "AUTH PLAIN $(printf '\0keeper\0Kept-by-Deplo-2026' | base64 -w 0)" "$jar.mail" || { echo "the mail password is gone: $(cat "$jar.mail")" >&2; exit 1; }
  grep -q "Kept reply" "$jar.mail" || { echo "the reply is not sent: $(cat "$jar.mail")" >&2; exit 1; }
  ;;
esac
