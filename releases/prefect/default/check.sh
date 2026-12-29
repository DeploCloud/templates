#!/bin/sh
# A flow with a scheduled deployment, a variable and a secret block, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-prefect-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  # The password is the whole login: it has no user name.
  curl -fsS -m 30 -H "Authorization: Basic $(printf %s "$password" | base64 -w 0)" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  flow=$(api flows/ --data '{"name": "Kept flow"}' | jq -re .id)
  api deployments/ --data "{\"name\": \"Kept deployment\", \"flow_id\": \"$flow\", \"schedules\": [{\"active\": true, \"schedule\": {\"cron\": \"0 0 1 1 *\", \"timezone\": \"UTC\"}}]}" >/dev/null
  api variables/ --data '{"name": "kept", "value": "Kept text"}' >/dev/null
  type=$(api block_types/slug/secret | jq -re .id)
  schema=$(api block_schemas/filter --data "{\"block_schemas\": {\"block_type_id\": {\"any_\": [\"$type\"]}}}" | jq -re '.[0].id')
  api block_documents/ --data "{\"name\": \"kept\", \"data\": {\"value\": \"kept-secret\"}, \"block_type_id\": \"$type\", \"block_schema_id\": \"$schema\"}" >/dev/null
  ;;
verify)
  api deployments/name/Kept%20flow/Kept%20deployment | jq -e '.schedules[0] | .active and .schedule.cron == "0 0 1 1 *"' >/dev/null || { echo "the deployment is gone" >&2; exit 1; }
  api variables/name/kept | jq -e '.value == "Kept text"' >/dev/null || { echo "the variable is gone" >&2; exit 1; }
  api "block_types/slug/secret/block_documents/name/kept?include_secrets=true" | jq -e '.data.value == "kept-secret"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
