#!/bin/sh
# A provider key, an access key and a combo, through the app's own API. Both keys come back decrypted.
set -eu
url=$2
password=$(docker exec "$3-omniroute-1" printenv INITIAL_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
api auth/login --data "{\"password\": \"$password\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api settings/feature-flags -X PUT --data '{"key": "ALLOW_API_KEY_REVEAL", "value": "true"}' >/dev/null
  api providers --data '{"provider": "openai", "name": "Kept provider", "apiKey": "sk-kept-secret"}' >/dev/null
  key=$(api keys --data '{"name": "Kept key"}' | jq -re .key)
  api combos --data '{"name": "kept", "description": "Kept text", "models": ["openai/gpt-4o"]}' >/dev/null
  curl -fsS -m 60 -o /dev/null -H "Authorization: Bearer $key" "$url/v1/models"
  ;;
verify)
  api providers | jq -e 'any(.connections[]; .name == "Kept provider" and .apiKey == "sk-kept-secret")' >/dev/null || { echo "the provider key is gone" >&2; exit 1; }
  id=$(api keys | jq -re '.keys[] | select(.name == "Kept key") | .id') || { echo "the access key is gone" >&2; exit 1; }
  key=$(api "keys/$id/reveal" | jq -re .key)
  curl -fsS -m 60 -o /dev/null -H "Authorization: Bearer $key" "$url/v1/models" || { echo "the access key no longer works" >&2; exit 1; }
  api combos | jq -e 'any(.combos[]; .name == "kept" and .description == "Kept text")' >/dev/null || { echo "the combo is gone" >&2; exit 1; }
  ;;
esac
