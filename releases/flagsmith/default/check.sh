#!/bin/sh
# An account with a feature, a user of the owner's app and a webhook with its secret, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Content-Type: application/json" ${token:+-H "Authorization: Token $token"} "$url/api/v1/$path" "$@"
}
sdk() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Environment-Key: $key" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  token=$(api auth/users/ --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "first_name": "Keeper", "last_name": "Kept"}' | jq -re .key)
  organisation=$(api organisations/ --data '{"name": "Kept organisation"}' | jq -re .id)
  project=$(api projects/ --data "{\"name\": \"Kept project\", \"organisation\": $organisation}" | jq -re .id)
  key=$(api environments/ --data "{\"name\": \"Kept environment\", \"project\": $project}" | jq -re .api_key)
  api "projects/$project/features/" --data '{"name": "kept_feature", "initial_value": "Kept value", "default_enabled": true}' >/dev/null
  api "environments/$key/webhooks/" --data '{"url": "https://example.com/kept", "enabled": false, "secret": "kept-secret"}' >/dev/null
  sdk identities/ --data '{"identifier": "keeper", "traits": [{"trait_key": "kept", "trait_value": "Kept trait"}]}' >/dev/null
  ;;
verify)
  token=$(api auth/login/ --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .key) || { echo "cannot log in" >&2; exit 1; }
  project=$(api projects/ | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  key=$(api "environments/?project=$project" | jq -re '.results[] | select(.name == "Kept environment") | .api_key') || { echo "the environment is gone" >&2; exit 1; }
  sdk "identities/?identifier=keeper" | jq -e '(.flags[] | .feature.name == "kept_feature" and .enabled and .feature_state_value == "Kept value") and (.traits[] | .trait_key == "kept" and .trait_value == "Kept trait")' >/dev/null ||
    { echo "the feature is gone, or its user" >&2; exit 1; }
  api "environments/$key/webhooks/" | jq -e 'any(.[]; .secret == "kept-secret")' >/dev/null || { echo "the webhook is gone, or its secret" >&2; exit 1; }
  ;;
esac
