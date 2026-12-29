#!/bin/sh
# A flag that is on, and the token an app reads it with, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
password=$(docker exec "$3-unleash-1" printenv UNLEASH_DEFAULT_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
api auth/simple/login --data "$(jq -n --arg password "$password" '{username: "admin", password: $password}')" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  # Only this answer shows the whole token: the flag keeps it, as an app would.
  token=$(api api/admin/api-tokens --data '{"tokenName": "kept-token", "type": "client", "environment": "development", "projects": ["default"]}' | jq -re .secret)
  api api/admin/projects/default/features --data "{\"name\": \"kept-flag\", \"type\": \"release\", \"description\": \"$token\"}" >/dev/null
  api api/admin/projects/default/features/kept-flag/environments/development/strategies \
    --data '{"name": "flexibleRollout", "parameters": {"rollout": "42", "stickiness": "default", "groupId": "kept-flag"}}' >/dev/null
  api api/admin/projects/default/features/kept-flag/environments/development/on -X POST >/dev/null
  ;;
verify)
  token=$(api api/admin/projects/default/features/kept-flag | jq -re .description) || { echo "the flag is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: $token" "$url/api/client/features" |
    jq -e '.features[] | select(.name == "kept-flag" and .enabled and .strategies[0].parameters.rollout == "42")' >/dev/null || { echo "the token does not read the flag as it was" >&2; exit 1; }
  ;;
esac
