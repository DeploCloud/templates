#!/bin/sh
# The owner, a project with a visitor's event, and a client whose name holds the secret that reads it, through the app's own API.
set -eu
url=$2
head=$(mktemp)
trap 'rm -f "$head"' EXIT
session=
api() {
  path=$1
  shift
  curl -fsS -m 60 -D "$head" -b "session=$session" -H "X-Forwarded-Proto: https" "$url/api/$path" "$@"
}
call() { api "trpc/$1" --json "{\"json\": $2}" | jq -ce .result.data.json; }
ask() { api "trpc/$1" -G --data-urlencode "input={\"json\": $2}" | jq -ce .result.data.json; }
signed_in() {
  session=$(tr -d '\r' <"$head" | sed -n 's/^set-cookie: session=\([^;]*\);.*/\1/Ip')
  [ -n "$session" ] || { echo "cannot log in" >&2; exit 1; }
}
event() { curl -fsS -m 60 "$url/api/export/events?event=kept_event" -H "openpanel-client-id: $1" -H "openpanel-client-secret: $2" | jq -e 'any(.data[]; .name == "kept_event" and .profileId == "keeper")' >/dev/null; }
case $1 in
seed)
  call auth.signUpEmail '{"firstName": "Keeper", "lastName": "Kept", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "confirmPassword": "Kept-by-Deplo-2026"}' >/dev/null
  signed_in
  site=$(call onboarding.project '{"organization": "Kept organization", "project": "Kept project", "domain": "https://kept.example.com", "cors": [], "website": true, "app": false, "backend": false, "timezone": "UTC"}')
  project=$(printf '%s' "$site" | jq -re .projectId)
  client=$(call client.create "{\"name\": \"Kept\", \"type\": \"read\", \"projectId\": \"$project\", \"organizationId\": $(printf '%s' "$site" | jq .organizationId)}")
  id=$(printf '%s' "$client" | jq -re .id)
  secret=$(printf '%s' "$client" | jq -re .secret)
  call client.update "{\"id\": \"$id\", \"name\": \"Kept $secret\"}" >/dev/null
  curl -fsS -m 60 -o /dev/null "$url/api/track" -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36" \
    -H "openpanel-client-id: $(printf '%s' "$site" | jq -r .id)" -H "openpanel-client-secret: $(printf '%s' "$site" | jq -r .secret)" \
    --json '{"type": "track", "payload": {"name": "kept_event", "profileId": "keeper", "properties": {"kept": "text"}}}'
  for _ in $(seq 60); do
    ! event "$id" "$secret" 2>/dev/null || exit 0
    sleep 2
  done
  echo "the event does not show up" >&2
  exit 1
  ;;
verify)
  call auth.signInEmail '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  signed_in
  organization=$(ask organization.list null | jq -re '.[] | select(.name == "Kept organization") | .id') || { echo "the organization is gone" >&2; exit 1; }
  project=$(ask project.list "{\"organizationId\": \"$organization\"}" | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  client=$(ask client.list "{\"projectId\": \"$project\"}" | jq -re '.[] | select(.name | startswith("Kept sec_")) | "\(.id) \(.name[5:])"') || { echo "the client is gone" >&2; exit 1; }
  event "${client% *}" "${client#* }" || { echo "the event is gone" >&2; exit 1; }
  ;;
esac
