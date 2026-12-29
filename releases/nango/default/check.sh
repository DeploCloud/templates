#!/bin/sh
# An integration with its secret and a customer's connection with a key, through the app's own API.
set -eu
url=$2
user=$(docker exec "$3-nango-server-1" printenv NANGO_DASHBOARD_USERNAME)
password=$(docker exec "$3-nango-server-1" printenv NANGO_DASHBOARD_PASSWORD)
key=$(curl -fsS -m 60 -u "$user:$password" "$url/api/v1/environment/api-keys?env=dev" | jq -re '.data[0].secret') || { echo "cannot log in" >&2; exit 1; }
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api integrations --data '{"provider": "github", "unique_key": "kept-github", "display_name": "Kept integration",
    "credentials": {"type": "OAUTH2", "client_id": "kept-client", "client_secret": "kept-secret", "scopes": "repo"}}' >/dev/null
  api integrations --data '{"provider": "private-api-bearer", "unique_key": "kept-api"}' >/dev/null
  api connections --data '{"provider_config_key": "kept-api", "connection_id": "kept-customer", "metadata": {"kept": "Kept text"},
    "credentials": {"type": "API_KEY", "apiKey": "kept-key"}}' >/dev/null
  ;;
verify)
  api "integrations/kept-github?include=credentials" | jq -e '.data | .display_name == "Kept integration" and .credentials.client_secret == "kept-secret"' >/dev/null ||
    { echo "the integration or its secret is gone" >&2; exit 1; }
  api "connections/kept-customer?provider_config_key=kept-api" | jq -e '.credentials.apiKey == "kept-key" and .metadata.kept == "Kept text"' >/dev/null ||
    { echo "the connection or its key is gone" >&2; exit 1; }
  ;;
esac
