#!/bin/sh
# A workspace with an issue and its file, by a user who signs in with the code sent by mail, through the app's own API.
# The mail server is this script, in the backend's container.
set -eu
[ "$1" != inputs ] || { printf 'SMTP_HOST=localhost\nSMTP_USERNAME=keeper@example.com\nSMTP_PASSWORD=Kept-by-Deplo-2026\n'; exit; }
url=$2
backend=$3-multica-backend-1
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "X-Workspace-ID: ${space:-}" "$url/$path" "$@"
}
# One mail: it answers every command and prints what it is sent.
mailbox='printf "220 kept\r\n"
while read -r line; do
  case $line in
  EHLO*) printf "250-kept\r\n250 AUTH PLAIN\r\n" ;;
  AUTH*) printf "235 ok\r\n" ;;
  DATA*) printf "354 go\r\n"; while read -r line; do echo "$line" >&2; case $line in .?) break ;; esac; done; printf "250 ok\r\n" ;;
  QUIT*) printf "221 bye\r\n"; exit ;;
  *) printf "250 ok\r\n" ;;
  esac
done'
login() {
  mail=$(mktemp)
  trap 'rm -f "$mail"' EXIT
  timeout 200 docker exec "$backend" timeout 200 nc -l -p 587 -e sh -c "$mailbox" >"$mail" 2>&1 &
  listener=$!
  sleep 1
  # It sends one code a minute.
  for _ in $(seq 8); do
    api auth/send-code -H "Content-Type: application/json" --data '{"email": "keeper@example.com"}' >/dev/null 2>&1 && break
    sleep 13
  done
  wait "$listener" || true
  code=$(grep -oE '>[0-9]{6}<' "$mail" | tr -d '<>')
  token=$(api auth/verify-code -H "Content-Type: application/json" --data "{\"email\": \"keeper@example.com\", \"code\": \"$code\"}" | jq -re .token) ||
    { echo "cannot log in: $(cat "$mail")" >&2; exit 1; }
}
login
case $1 in
seed)
  space=$(api api/workspaces -H "Content-Type: application/json" --data '{"name": "Kept workspace", "slug": "kept-workspace"}' | jq -re .id)
  issue=$(api api/issues -H "Content-Type: application/json" --data '{"title": "Kept issue", "description": "Kept text"}' | jq -re .id)
  echo "Kept file" | api api/upload-file -F "issue_id=$issue" -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  space=$(api api/workspaces | jq -re '.[] | select(.slug == "kept-workspace") | .id') || { echo "the workspace is gone" >&2; exit 1; }
  issue=$(api api/issues | jq -re '.issues[] | select(.title == "Kept issue") | .id') || { echo "the issue is gone" >&2; exit 1; }
  file=$(api "api/issues/$issue/attachments" | jq -re '.[] | select(.filename == "kept.txt") | .id') || { echo "its attachment is gone" >&2; exit 1; }
  api "api/attachments/$file/download" | grep -q "Kept file" || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
