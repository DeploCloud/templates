#!/bin/sh
# A number with its own token and settings, a message it received, and the webhook and its secret. The message comes in
# as from a channel of the user's own, because a WhatsApp number needs a real phone.
set -eu
url=$2
key=Kept-by-Deplo-2026
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "apikey: $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
message() { api chat/findMessages/kept --data '{"where": {"key": {"remoteJid": "15550002026@s.whatsapp.net"}}}' | jq -e '.messages.records[] | select(.message.conversation == "Kept text" and .pushName == "Kept friend")' >/dev/null; }
case $1 in
seed)
  key=$(docker exec "$3-evolution-api-1" printenv AUTHENTICATION_API_KEY)
  api instance/create --data '{"instanceName": "kept", "integration": "EVOLUTION", "number": "15550001999", "token": "Kept-by-Deplo-2026", "rejectCall": true, "msgCall": "Kept answer"}' >/dev/null
  api webhook/evolution --data '{"numberId": "15550001999", "pushName": "Kept friend", "messageType": "conversation",
    "key": {"id": "kept", "remoteJid": "15550002026@s.whatsapp.net", "fromMe": false}, "message": {"conversation": "Kept text"}}' >/dev/null
  for _ in $(seq 20); do
    message && break
    sleep 1
  done
  api webhook/set/kept --data '{"webhook": {"enabled": true, "url": "https://kept.example.com/hook", "headers": {"Authorization": "Kept-by-Deplo-2026"}, "events": ["MESSAGES_UPSERT"]}}' >/dev/null
  ;;
verify)
  api instance/fetchInstances | jq -e '.[] | select(.name == "kept" and .number == "15550001999")' >/dev/null || { echo "the number is gone, or its token is refused" >&2; exit 1; }
  api settings/find/kept | jq -e '.rejectCall and .msgCall == "Kept answer"' >/dev/null || { echo "its settings are gone" >&2; exit 1; }
  message || { echo "the message is gone" >&2; exit 1; }
  api webhook/find/kept | jq -e '.url == "https://kept.example.com/hook" and .headers.Authorization == "Kept-by-Deplo-2026"' >/dev/null || { echo "the webhook lost its secret" >&2; exit 1; }
  ;;
esac
