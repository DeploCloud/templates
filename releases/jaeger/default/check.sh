#!/bin/sh
# A trace, sent the way an app sends its own and read back through the app's own API.
set -eu
url=$2
trace=6b6570742d62792d6465706c6f323032
case $1 in
seed)
  # Apps send their traces to a second port, which the domain serves under /v1/traces.
  otlp=http://$(docker inspect "$3-jaeger-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):4318
  now=$(date +%s)
  curl -fsS -m 30 -o /dev/null -H "Content-Type: application/json" "$otlp/v1/traces" --data "{\"resourceSpans\": [{
    \"resource\": {\"attributes\": [{\"key\": \"service.name\", \"value\": {\"stringValue\": \"kept-service\"}}]},
    \"scopeSpans\": [{\"spans\": [{\"traceId\": \"$trace\", \"spanId\": \"6b6570746b657074\", \"name\": \"Kept span\", \"kind\": 2,
      \"startTimeUnixNano\": \"${now}000000000\", \"endTimeUnixNano\": \"${now}500000000\",
      \"attributes\": [{\"key\": \"kept.text\", \"value\": {\"stringValue\": \"Kept text\"}}]}]}]}]}"
  for _ in $(seq 30); do
    curl -fsS -m 30 "$url/api/v3/traces/$trace" >/dev/null 2>&1 && exit
    sleep 1
  done
  echo "the trace does not arrive" >&2
  exit 1
  ;;
verify)
  curl -fsS -m 30 "$url/api/v3/services" | jq -e '.services | index("kept-service")' >/dev/null || { echo "the service is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/api/v3/traces/$trace" | jq -e 'any(.result.resourceSpans[].scopeSpans[].spans[];
    .name == "Kept span" and any(.attributes[]; .key == "kept.text" and .value.stringValue == "Kept text"))' >/dev/null || { echo "the trace is gone" >&2; exit 1; }
  ;;
esac
