#!/bin/sh
# The owner's account, an automation made in the app and a helper the owner wrote in configuration.yaml.
set -eu
url=$2
client=https://app.example.com/
json="Content-Type: application/json"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
enter() { token=$(api auth/token -d grant_type=authorization_code --data-urlencode "client_id=$client" -d "code=$1" | jq -re .access_token); }
case $1 in
seed)
  enter "$(api api/onboarding/users -H "$json" --data "{\"client_id\": \"$client\", \"name\": \"Keeper\", \"username\": \"keeper\", \"password\": \"Kept-by-Deplo-2026\", \"language\": \"en\"}" | jq -re .auth_code)"
  api api/config/automation/config/kept -H "$json" --data '{"alias": "Kept automation", "description": "Kept text",
    "triggers": [{"trigger": "time", "at": "07:00:00"}], "conditions": [], "actions": [{"action": "input_text.reload"}], "mode": "single"}' >/dev/null
  docker exec "$3-homeassistant-1" sh -c 'printf "\ninput_text:\n  kept:\n    initial: Kept text\n" >>/config/configuration.yaml'
  api api/services/input_text/reload -X POST >/dev/null
  ;;
verify)
  flow=$(api auth/login_flow -H "$json" --data "{\"client_id\": \"$client\", \"handler\": [\"homeassistant\", null], \"redirect_uri\": \"$client\"}" | jq -re .flow_id)
  enter "$(api "auth/login_flow/$flow" -H "$json" --data "{\"client_id\": \"$client\", \"username\": \"keeper\", \"password\": \"Kept-by-Deplo-2026\"}" | jq -re .result)" || { echo "cannot log in" >&2; exit 1; }
  # The page answers while the rest still starts.
  for _ in $(seq 60); do
    api api/config | jq -e '.state == "RUNNING"' >/dev/null && break
    sleep 2
  done
  api api/config/automation/config/kept | jq -e '.alias == "Kept automation" and .description == "Kept text"' >/dev/null || { echo "the automation is gone" >&2; exit 1; }
  api api/states/automation.kept_automation | jq -e '.state == "on"' >/dev/null || { echo "the automation does not run" >&2; exit 1; }
  api api/states/input_text.kept | jq -e '.state == "Kept text"' >/dev/null || { echo "the helper of configuration.yaml is gone" >&2; exit 1; }
  ;;
esac
