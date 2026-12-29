#!/bin/sh
# An owner, an inbox and a customer's conversation with a file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "api_access_token: ${token:-}" "$url/$path" "$@"
}
login() {
  user=$(api auth/sign_in -H "Content-Type: application/json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  token=$(echo "$user" | jq -re .data.access_token)
  account=api/v1/accounts/$(echo "$user" | jq -re .data.account_id)
}
case $1 in
seed)
  jar=$(mktemp)
  trap 'rm -f "$jar"' EXIT
  csrf=$(api installation/onboarding -c "$jar" | grep -o 'name="authenticity_token" value="[^"]*"' | head -n 1 | cut -d '"' -f 4)
  api installation/onboarding -b "$jar" -o /dev/null --data-urlencode "authenticity_token=$csrf" --data-urlencode "user[name]=Keeper" \
    --data-urlencode "user[company]=Kept company" --data-urlencode "user[email]=keeper@example.com" --data-urlencode "user[password]=Kept-by-Deplo-2026"
  login
  inbox=$(api "$account/inboxes" -H "Content-Type: application/json" --data '{"name": "Kept inbox", "channel": {"type": "api", "webhook_url": ""}}' | jq -re .id)
  contact=$(api "$account/contacts" -H "Content-Type: application/json" --data "{\"name\": \"Kept customer\", \"email\": \"customer@example.com\", \"inbox_id\": $inbox}")
  source=$(echo "$contact" | jq -re .payload.contact_inbox.source_id)
  contact=$(echo "$contact" | jq -re .payload.contact.id)
  id=$(api "$account/conversations" -H "Content-Type: application/json" --data "{\"source_id\": \"$source\", \"inbox_id\": $inbox, \"contact_id\": $contact}" | jq -re .id)
  echo "Kept file" | api "$account/conversations/$id/messages" -F "content=Kept answer" -F message_type=outgoing -F "attachments[]=@-;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  login
  contact=$(api "$account/contacts/search?q=customer@example.com" | jq -re '.payload[] | select(.name == "Kept customer") | .id') || { echo "the customer is gone" >&2; exit 1; }
  id=$(api "$account/contacts/$contact/conversations" | jq -re '.payload[0].id') || { echo "the conversation is gone" >&2; exit 1; }
  file=$(api "$account/conversations/$id/messages" | jq -re '.payload[] | select(.content == "Kept answer") | .attachments[0].data_url') || { echo "its message is gone" >&2; exit 1; }
  file=$(api "${file#https://app.example.com/}" -o /dev/null -w '%{redirect_url}')
  curl -fsS -m 30 "$url/${file#*://*/}" | grep -q "Kept file" || { echo "its file is gone: $file" >&2; exit 1; }
  ;;
esac
