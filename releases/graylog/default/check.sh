#!/bin/sh
# An input, a message sent to it that holds an API token, and a stream, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-graylog-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "$user" -H "X-Requested-By: check" -H "Accept: application/json" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
message() { api "search/messages?query=kept_id:kept&timerange=7d&fields=message,kept_token" | jq -re '.datarows[] | select(.[0] == "Kept message") | .[1]'; }
user="admin:$password"
api system >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  token=$(api users/local:admin/tokens/kept --data '{}' | jq -re .token)
  api system/inputs --data '{"title": "Kept input", "type": "org.graylog2.inputs.gelf.http.GELFHttpInput", "global": true, "configuration": {"bind_address": "0.0.0.0", "port": 12201, "recv_buffer_size": 1048576, "tls_enable": false, "tcp_keepalive": false, "enable_bulk_receiving": false, "enable_cors": true}}' >/dev/null
  set=$(api system/indices/index_sets | jq -re '.index_sets[] | select(.default) | .id')
  api streams --data "{\"entity\": {\"title\": \"Kept stream\", \"description\": \"Kept text\", \"rules\": [], \"matching_type\": \"AND\", \"remove_matches_from_default_stream\": false, \"index_set_id\": \"$set\"}}" >/dev/null
  gelf=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$3-graylog-1" | cut -d ' ' -f 1):12201/gelf
  for _ in $(seq 30); do
    curl -fsS -m 10 "$gelf" --data "{\"version\": \"1.1\", \"host\": \"kept.example.com\", \"short_message\": \"Kept message\", \"_kept_id\": \"kept\", \"_kept_token\": \"$token\"}" 2>/dev/null && break
    sleep 2
  done
  # The message is written to the search index a moment later.
  for _ in $(seq 30); do
    [ -z "$(message 2>/dev/null)" ] || exit 0
    sleep 2
  done
  echo "the message never arrived" >&2
  exit 1
  ;;
verify)
  api streams | jq -e 'any(.streams[]; .title == "Kept stream" and .description == "Kept text")' >/dev/null || { echo "the stream is gone" >&2; exit 1; }
  api system/inputs | jq -e 'any(.inputs[]; .title == "Kept input" and .attributes.port == 12201)' >/dev/null || { echo "the input is gone" >&2; exit 1; }
  token=$(message) || { echo "the message is gone" >&2; exit 1; }
  user="$token:token"
  api system >/dev/null || { echo "the API token is gone" >&2; exit 1; }
  ;;
esac
