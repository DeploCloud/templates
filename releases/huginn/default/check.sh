#!/bin/sh
# A credential, and two agents with the event one passed to the other, through the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-huginn-1" printenv SEED_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-CSRF-Token: ${csrf:-}" "$url/$path" "$@"
}
token() { web "$1" | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p'; }
api() { web "$@" -H "Accept: application/json" -H "Content-Type: application/json"; }
csrf=$(token users/sign_in)
web users/sign_in -o /dev/null --data-urlencode "user[login]=admin" --data-urlencode "user[password]=$password"
api agents.json | jq -e 'type == "array"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
passed() {
  id=$(api agents.json | jq -re '.[] | select(.name == "Kept reader") | .id') || return 1
  api "agents/$id/events.json" | jq -e 'any(.[]; .payload.message == "Kept secret: Kept event")' >/dev/null
}
case $1 in
seed)
  csrf=$(token agents)
  api user_credentials.json --data '{"user_credential": {"credential_name": "kept", "credential_value": "Kept secret", "mode": "text"}}' >/dev/null
  hook=$(api agents.json --data '{"agent": {"type": "Agents::WebhookAgent", "name": "Kept hook", "options": {
    "secret": "kept", "expected_receive_period_in_days": 1, "payload_path": "$"
  }}}')
  id=$(echo "$hook" | jq -re .id)
  api agents.json --data "{\"agent\": {\"type\": \"Agents::EventFormattingAgent\", \"name\": \"Kept reader\", \"propagate_immediately\": true, \"source_ids\": [$id], \"options\": {
    \"instructions\": {\"message\": \"{% credential kept %}: {{text}}\"}, \"mode\": \"clean\"
  }}}" >/dev/null
  curl -fsS -m 30 -o /dev/null "$url/users/$(echo "$hook" | jq -re .user_id)/web_requests/$id/kept" -d "text=Kept event"
  # The worker passes the event on.
  for _ in $(seq 60); do
    passed 2>/dev/null && exit
    sleep 2
  done
  echo "the event was never passed on" >&2
  exit 1
  ;;
verify)
  passed || { echo "the agents or their event are gone" >&2; exit 1; }
  api user_credentials.json | jq -e 'any(.[]; .credential_name == "kept" and .credential_value == "Kept secret")' >/dev/null || { echo "the credential is gone" >&2; exit 1; }
  ;;
esac
