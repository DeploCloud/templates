#!/bin/sh
# A conversation, the agent's character, a scheduled job, a file and a provider's key, through the dashboard's own API.
set -eu
password=$(docker exec "$3-hermes-agent-1" printenv HERMES_DASHBOARD_BASIC_AUTH_PASSWORD)
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
api auth/password-login --data "{\"provider\": \"basic\", \"username\": \"admin\", \"password\": \"$password\"}" | jq -e .ok >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  # Answers 503 until the gateway next to the dashboard is up.
  api api/sessions/import --retry 20 --retry-delay 3 --data '{"request_id": "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01", "expected_revision": 0, "sessions": [{"id": "kept-session", "source": "cli", "title": "Kept conversation", "started_at": 1767323045, "messages": [
    {"role": "user", "content": "Kept question", "timestamp": 1767323045}, {"role": "assistant", "content": "Kept answer", "timestamp": 1767323046}
  ]}]}' | jq -e .ok >/dev/null
  api api/profiles/default/soul -X PUT --data '{"content": "Kept character"}' >/dev/null
  api api/cron/jobs --data '{"name": "Kept job", "prompt": "Kept prompt", "schedule": "0 9 * * *", "paused": true}' >/dev/null
  api api/files/upload --data "{\"path\": \"kept.txt\", \"data_url\": \"data:text/plain;base64,$(printf 'Kept file' | base64)\"}" >/dev/null
  api api/env -X PUT --data '{"key": "KEPT_API_KEY", "value": "Kept-by-Deplo-2026"}' >/dev/null
  ;;
verify)
  api api/sessions/kept-session/messages | jq -e 'any(.messages[]; .content == "Kept answer")' >/dev/null || { echo "the conversation is gone" >&2; exit 1; }
  api api/profiles/default/soul | jq -e '.content == "Kept character"' >/dev/null || { echo "the character is gone" >&2; exit 1; }
  api api/cron/jobs | jq -e 'any((.jobs? // .)[]; .name == "Kept job" and .prompt == "Kept prompt")' >/dev/null || { echo "the job is gone" >&2; exit 1; }
  [ "$(api "api/files/download?path=kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  api api/env/reveal --data '{"key": "KEPT_API_KEY"}' | jq -e '.value == "Kept-by-Deplo-2026"' >/dev/null || { echo "the key is gone" >&2; exit 1; }
  ;;
esac
