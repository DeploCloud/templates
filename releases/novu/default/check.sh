#!/bin/sh
# An account with a workflow, the notification it sent to a subscriber and a provider's key, through the app's own API.
set -eu
# The page and the API are two services: the domain sends /v1 and /v2 to the second.
api=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-novu-api-1"):3000
json="Content-Type: application/json"
call() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Authorization: ${auth:-}" ${environment:+-H "Novu-Environment-Id: $environment"} -H "$json" "$api/$path" "$@"
}
login() {
  answer=$(call "$1" --data "$2") || { echo "cannot log in: $answer" >&2; exit 1; }
  auth="Bearer $(echo "$answer" | jq -re '.data.token // .token')"
  environments=$(call v1/environments)
  environment=$(echo "$environments" | jq -re '.data[] | select(.name == "Development") | ._id') || { echo "no environment: $environments" >&2; exit 1; }
}
sent() {
  key=$(call v1/environments/api-keys | jq -re '.data[0].key')
  (auth="ApiKey $key" && call "v1/messages?subscriberId=kept-subscriber") | jq -e 'any(.data[]; .channel == "in_app" and .content == "Kept text")' >/dev/null
}
curl -fsS -m 30 -o /dev/null "$2/"
case $1 in
seed)
  login v1/auth/register '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "firstName": "Keeper", "lastName": "Keeper", "organizationName": "Kept company"}'
  call v2/workflows --data '{"name": "Kept workflow", "workflowId": "kept-workflow", "active": true, "steps": [
    {"name": "Kept step", "type": "in_app", "controlValues": {"subject": "Kept subject", "body": "Kept text"}}
  ]}' >/dev/null
  call v1/integrations --data "{\"name\": \"Kept provider\", \"providerId\": \"twilio\", \"channel\": \"sms\", \"_environmentId\": \"$environment\", \"active\": false, \"check\": false,
    \"credentials\": {\"accountSid\": \"kept\", \"token\": \"kept-secret\", \"from\": \"+15550100\"}}" >/dev/null
  key=$(call v1/environments/api-keys | jq -re '.data[0].key')
  (auth="ApiKey $key" && call v1/events/trigger --data '{"name": "kept-workflow", "to": {"subscriberId": "kept-subscriber", "firstName": "Keeper"}, "payload": {}}') >/dev/null
  for _ in $(seq 40); do
    ! sent || exit 0
    sleep 2
  done
  echo "the notification never arrived: $(call v1/notifications)" >&2
  exit 1
  ;;
verify)
  login v1/auth/login '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  call v2/workflows/kept-workflow | jq -e '.data.name == "Kept workflow"' >/dev/null || { echo "the workflow is gone" >&2; exit 1; }
  sent || { echo "the notification is gone" >&2; exit 1; }
  call v1/integrations | jq -e 'any(.data[]; .name == "Kept provider" and .credentials.token == "kept-secret")' >/dev/null || { echo "the provider's key is gone" >&2; exit 1; }
  ;;
esac
