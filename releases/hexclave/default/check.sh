#!/bin/sh
# A project with a user, that user's sign-in in the analytics, and the project's secret server key, through the app's own API.
set -eu
app=$(docker inspect "$3-hexclave-1" --format '{{range .Config.Env}}{{println .}}{{end}}')
env() { printf '%s\n' "$app" | sed -n "s/^$1=//p"; }
api=http://$(docker inspect "$3-hexclave-1" --format '{{range .NetworkSettings.Networks}}{{println .IPAddress}}{{end}}' | head -n 1):8102/api/latest
# The dashboard's own key, which the app derives from its secret at every start.
dashboard=$(printf internal-project-publishable-client-key | openssl dgst -sha256 -hmac "$(env HEXCLAVE_SERVER_SECRET)" -binary | base64 -w 0)
call() {
  path=$1
  shift
  curl -fsS -m 60 "$api/$path" "$@"
}
# The admin in the dashboard.
owner() {
  path=$1
  shift
  call "$path" -H "x-stack-access-type: client" -H "x-stack-project-id: internal" -H "x-stack-publishable-client-key: $dashboard" -H "x-stack-access-token: ${token:-}" "$@"
}
# An app that uses the project.
server() {
  path=$1
  shift
  call "$path" -H "x-stack-access-type: server" -H "x-stack-project-id: $project" -H "x-stack-secret-server-key: $key" "$@"
}
login() {
  for _ in $(seq 60); do
    token=$(owner auth/password/sign-in --json "{\"email\": \"$(env ADMIN_EMAIL)\", \"password\": \"$(env ADMIN_PASSWORD)\"}" 2>/dev/null | jq -re .access_token) && return
    sleep 2
  done
  echo "cannot log in" >&2
  exit 1
}
keeper() { server auth/password/sign-in --json '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .user_id; }
signed_in() {
  server analytics/query --json "{\"query\": \"SELECT count() AS count FROM default.events WHERE user_id = {id:String}\", \"params\": {\"id\": \"$1\"}}" | jq -re '.result[0].count | tonumber'
}
login
case $1 in
seed)
  team=$(owner "teams?user_id=me" | jq -re '.items[0].id')
  project=$(owner internal/projects --json "{\"display_name\": \"Kept project\", \"owner_team_id\": \"$team\", \"config\": {\"credential_enabled\": true}}" | jq -re .id)
  key=$(call internal/api-keys -H "x-stack-access-type: admin" -H "x-stack-project-id: $project" -H "x-stack-admin-access-token: $token" \
    --json "{\"description\": \"Kept key\", \"has_publishable_client_key\": false, \"has_secret_server_key\": true, \"has_super_secret_admin_key\": false, \"expires_at_millis\": 4102444800000}" | jq -re .secret_server_key)
  server users --json "{\"display_name\": \"Keeper\", \"primary_email\": \"keeper@example.com\", \"primary_email_auth_enabled\": true, \"password\": \"Kept-by-Deplo-2026\", \"server_metadata\": {\"kept\": \"$key\"}}" >/dev/null
  id=$(keeper)
  for _ in $(seq 30); do
    count=$(signed_in "$id") && [ "$count" != 0 ] && exit 0
    sleep 2
  done
  echo "the sign-in does not show up in the analytics" >&2
  exit 1
  ;;
verify)
  project=$(owner internal/projects | jq -re '.items[] | select(.display_name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  user=$(call users -H "x-stack-access-type: admin" -H "x-stack-project-id: $project" -H "x-stack-admin-access-token: $token" | jq -ce '.items[] | select(.primary_email == "keeper@example.com")') || { echo "the user is gone" >&2; exit 1; }
  key=$(printf '%s' "$user" | jq -re .server_metadata.kept) || { echo "the user lost its data" >&2; exit 1; }
  # Before this sign-in adds its own.
  count=$(signed_in "$(printf '%s' "$user" | jq -r .id)") || { echo "the secret key no longer works" >&2; exit 1; }
  [ "$count" -ge 1 ] || { echo "the analytics are gone" >&2; exit 1; }
  keeper >/dev/null || { echo "the user cannot log in" >&2; exit 1; }
  ;;
esac
