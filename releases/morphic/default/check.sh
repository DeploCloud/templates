#!/bin/sh
# The first account and a chat with what the user wrote in it, through the app's own API.
# The key is a dummy: the app keeps the message before the model refuses to answer.
set -eu
[ "$1" != inputs ] || { printf 'OPENAI_API_KEY=kept-key\nBOOTSTRAP_ADMIN_EMAIL=keeper@example.com\n'; exit; }
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 90 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
# A form of a page: the id of what it calls is in one of the page's scripts.
form() {
  for script in $(api "$1" | grep -oE '/_next/static/[^"\\ ]+\.js' | sort -u); do
    action=$(api "${script#/}" | grep -oE "[0-9a-f]{40,42}\"[^()]{0,120}\"$2\"" | head -n 1 | cut -d '"' -f 1)
    [ -z "$action" ] || break
  done
  [ -n "${action:-}" ] || { echo "the page $1 has no $2" >&2; return 1; }
  answer=$(api "$1" -H "Next-Action: $action" -H "Accept: text/x-component" -H "Content-Type: text/plain;charset=UTF-8" --data '[{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}]')
  case $answer in *'"success":true'*) ;; *) echo "$2: $answer" >&2; return 1 ;; esac
}
chat() { api "api/chats/$(api api/chats | jq -r '.chats[0].id // "none"')" | jq -e '.messages | any(.role == "user" and (.parts | any(.text == "Kept question")))' >/dev/null; }
for _ in $(seq 60); do
  api auth/login >/dev/null 2>&1 && ready=1 && break
  sleep 2
done
[ -n "${ready:-}" ] || { echo "the app does not answer" >&2; exit 1; }
case $1 in
seed)
  form auth/sign-up signUp
  api api/chat -b "selectedModel=openai:gpt-4o" -H "Content-Type: application/json" >/dev/null \
    --data '{"chatId": "kept-chat", "trigger": "submit-message", "isNewChat": true, "message": {"id": "kept-message", "role": "user", "parts": [{"type": "text", "text": "Kept question"}]}}' || true
  chat
  ;;
verify)
  form auth/login signIn || { echo "cannot log in" >&2; exit 1; }
  chat || { echo "the chat is gone" >&2; exit 1; }
  ;;
esac
