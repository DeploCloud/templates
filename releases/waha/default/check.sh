#!/bin/sh
# A session not yet paired, with its webhook and its secret, and an API key made for it, through the app's own API.
# Pairing needs a real phone.
set -eu
url=$2
key=$(docker exec "$3-waha-1" printenv WAHA_API_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Api-Key: $key" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
api sessions >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api sessions --data '{"name": "default", "start": false}' >/dev/null
  kept=$(api keys --data '{"isAdmin": false, "session": "default", "isActive": true}' | jq -re .key)
  api sessions/default -X PUT --data "{\"config\": {\"metadata\": {\"kept.key\": \"$kept\"}, \"webhooks\": [
    {\"url\": \"https://kept.example.com/hook\", \"events\": [\"message\"], \"hmac\": {\"key\": \"Kept-by-Deplo-2026\"}}
  ]}}" >/dev/null
  ;;
verify)
  config=$(api "sessions?all=true" | jq -ce '.[] | select(.name == "default") | .config') || { echo "the session is gone" >&2; exit 1; }
  echo "$config" | jq -e '.webhooks[] | select(.url == "https://kept.example.com/hook" and .hmac.key == "Kept-by-Deplo-2026")' >/dev/null || { echo "its webhook lost its secret: $config" >&2; exit 1; }
  key=$(echo "$config" | jq -re '.metadata["kept.key"]')
  api sessions/default | jq -e '.name == "default"' >/dev/null || { echo "the API key no longer works" >&2; exit 1; }
  ;;
esac
