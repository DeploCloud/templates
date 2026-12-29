#!/bin/sh
# An account and a conversation it imported, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  # It refuses who does not look like a browser.
  curl -fsS -m 30 -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36" \
    -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
login() {
  token=$(api auth/login -H "Content-Type: application/json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) ||
    { echo "cannot log in" >&2; exit 1; }
}
messages() {
  id=$(api convos | jq -re '.conversations[] | select(.title == "Kept conversation") | .conversationId') || return 1
  api "messages/$id" | jq -e 'any(.[]; .text == "Kept question") and any(.[]; .text == "Kept answer")' >/dev/null
}
case $1 in
seed)
  api auth/register -H "Content-Type: application/json" --data '{
    "name": "Keeper", "username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "confirm_password": "Kept-by-Deplo-2026"
  }' >/dev/null
  login
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  cat >"$file" <<'JSON'
{
  "conversationId": "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01", "endpoint": "openAI", "title": "Kept conversation", "recursive": false,
  "options": {"model": "gpt-4o"},
  "messages": [
    {"messageId": "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a02", "parentMessageId": "00000000-0000-0000-0000-000000000000", "sender": "User", "isCreatedByUser": true, "text": "Kept question"},
    {"messageId": "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a03", "parentMessageId": "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a02", "sender": "GPT", "isCreatedByUser": false, "text": "Kept answer"}
  ]
}
JSON
  api convos/import -F "file=@$file;type=application/json;filename=kept.json" >/dev/null
  # The import goes on after the answer.
  for _ in $(seq 15); do
    messages 2>/dev/null && break
    sleep 1
  done
  ;;
verify)
  login
  messages || { echo "the conversation is gone" >&2; exit 1; }
  ;;
esac
