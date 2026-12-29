#!/bin/sh
# A session not yet paired, with its webhook, and a template that holds a key for an app, through the app's own API.
set -eu
url=$2/api
key=$(docker exec "$3-openwa-1" printenv API_MASTER_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-API-Key: $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
api sessions >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  session=$(api sessions --data '{"name": "kept-session", "config": {"maxReconnectAttempts": 7}}' | jq -re .id)
  api "sessions/$session/webhooks" --data '{"url": "https://example.com/kept", "events": ["message.received"], "secret": "Kept-by-Deplo-2026"}' >/dev/null
  kept=$(api auth/api-keys --data '{"name": "Kept key", "role": "viewer"}' | jq -re .apiKey)
  api "sessions/$session/templates" --data "{\"name\": \"kept-template\", \"body\": \"Kept key: $kept\"}" >/dev/null
  ;;
verify)
  session=$(api sessions | jq -re '(.data? // .)[] | select(.name == "kept-session") | .id') || { echo "the session is gone" >&2; exit 1; }
  api "sessions/$session/config" | jq -e '[.. | .maxReconnectAttempts?] | any(. == 7)' >/dev/null || { echo "the session lost its settings" >&2; exit 1; }
  api "sessions/$session/webhooks" | jq -e 'any((.data? // .)[]; .url == "https://example.com/kept")' >/dev/null || { echo "its webhook is gone" >&2; exit 1; }
  key=$(api "sessions/$session/templates" | jq -re '(.data? // .)[] | select(.name == "kept-template") | .body | ltrimstr("Kept key: ")') || { echo "its template is gone" >&2; exit 1; }
  api auth/validate -X POST | jq -e '.role == "viewer"' >/dev/null || { echo "the key no longer works" >&2; exit 1; }
  ;;
esac
