#!/bin/sh
# A sign-in cookie in the browser's saved profile, the log of a visited page and an exported log, through the app's own API.
set -eu
url=$2
key=$(docker exec "$3-steel-browser-gateway-1" printenv STEEL_API_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 90 -H "Steel-Api-Key: $key" "$url/v1/$path" "$@"
}
visited() { api "logs/query?limit=1000" | jq -e '[.events[] | tostring | select(contains("kept-page"))] | length > 0' >/dev/null; }
case $1 in
seed)
  id=$(api sessions --json "{\"persist\": true, \"sessionContext\": {\"cookies\": [{\"name\": \"kept\", \"value\": \"kept-secret\", \"domain\": \"example.com\", \"path\": \"/\", \"expires\": $(($(date +%s) + 8640000))}]}}" | jq -re .id)
  api scrape --json '{"url": "http://localhost:3000/v1/health?kept-page"}' >/dev/null
  api "sessions/$id/context" | jq -e '.cookies[] | select(.name == "kept")' >/dev/null
  # The browser writes its cookies to disk every 30 seconds.
  sleep 35
  api "sessions/$id/release" -X POST >/dev/null
  visited
  file=$(api logs/export -X POST | jq -re .filePath)
  sum=$(docker exec "$3-steel-browser-1" sha256sum "$file")
  docker exec "$3-steel-browser-1" mv "$file" "/tmp/steel-browser-exports/kept-${sum%% *}.parquet"
  ;;
verify)
  visited || { echo "the log is gone" >&2; exit 1; }
  # The exported file is named after its checksum.
  docker exec "$3-steel-browser-1" sh -c 'cd /tmp/steel-browser-exports && file=$(ls kept-*.parquet) && sha256sum "$file" | grep -q "^$(echo "$file" | cut -c 6-69) "' || { echo "the exported log is gone" >&2; exit 1; }
  id=$(api sessions --json '{"persist": true}' | jq -re .id)
  cookies=$(api "sessions/$id/context" | jq -c '.cookies // []')
  api "sessions/$id/release" -X POST >/dev/null
  printf '%s' "$cookies" | jq -e '.[] | select(.name == "kept" and .value == "kept-secret")' >/dev/null || { echo "the saved profile lost its cookie: $cookies" >&2; exit 1; }
  ;;
esac
