#!/bin/sh
# A project with a page and the key of an AI provider, through the app's own API.
set -eu
token=$(docker exec "$3-open-design-1" printenv OD_API_TOKEN)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "Origin: https://app.example.com" -H "Host: app.example.com" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  api projects --data '{"id": "kept-project", "name": "Kept project"}' >/dev/null
  api projects/kept-project/files --data '{"name": "kept.html", "content": "<h1>Kept page</h1>"}' >/dev/null
  api media/config -X PUT --data '{"providers": {"openai": {"apiKey": "sk-kept-provider-2026"}}}' >/dev/null
  ;;
verify)
  api projects | jq -e '.projects[] | select(.id == "kept-project" and .name == "Kept project")' >/dev/null || { echo "the project is gone" >&2; exit 1; }
  api projects/kept-project/raw/kept.html | grep -q "Kept page" || { echo "its page is gone" >&2; exit 1; }
  api media/config | jq -e '.providers.openai | .source == "stored" and .apiKeyTail == "2026"' >/dev/null || { echo "the provider's key is gone" >&2; exit 1; }
  ;;
esac
