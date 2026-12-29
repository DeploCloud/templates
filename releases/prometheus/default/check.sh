#!/bin/sh
# A measurement sent by another app, read back with a query, both through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-prometheus-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  api otlp/v1/metrics -H "Content-Type: application/json" --data "{\"resourceMetrics\": [{
    \"resource\": {\"attributes\": [{\"key\": \"service.name\", \"value\": {\"stringValue\": \"keeper\"}}]},
    \"scopeMetrics\": [{\"metrics\": [{\"name\": \"kept\", \"gauge\": {\"dataPoints\": [{
      \"asDouble\": 42, \"timeUnixNano\": \"$(date +%s)000000000\", \"attributes\": [{\"key\": \"text\", \"value\": {\"stringValue\": \"Kept text\"}}]
    }]}}]}]
  }]}" >/dev/null
  ;;
verify)
  api query --data-urlencode 'query=last_over_time(kept{text="Kept text"}[1d])' | jq -e '.data.result[0].value[1] == "42"' >/dev/null || { echo "the measurement is gone" >&2; exit 1; }
  ;;
esac
