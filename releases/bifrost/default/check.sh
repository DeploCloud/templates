#!/bin/sh
# An AI provider with its key, an app's own key and the log of its question, through the app's own API.
# The provider is this script, in the app's container.
set -eu
url=$2
bifrost=$3-bifrost-1
user=$(docker exec "$bifrost" printenv BIFROST_ADMIN_USERNAME)
password=$(docker exec "$bifrost" printenv BIFROST_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
# One request: it prints what it is sent and answers.
provider='size=0
while read -r line; do
  line=$(printf %s "$line" | tr -d "\r")
  echo "$line" >&2
  [ -n "$line" ] || break
  case $line in [Cc]ontent-[Ll]ength:*) size=${line#*: } ;; esac
done
head -c "$size" >&2
text="{\"id\":\"kept\",\"object\":\"chat.completion\",\"created\":1,\"model\":\"kept-model\",\"choices\":[{\"index\":0,\"finish_reason\":\"stop\",\"message\":{\"role\":\"assistant\",\"content\":\"Kept answer\"}}],\"usage\":{\"prompt_tokens\":1,\"completion_tokens\":1,\"total_tokens\":2}}"
printf "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %s\r\nConnection: close\r\n\r\n%s" "${#text}" "$text"'
# ask <question>: with the app's key, and the provider has to get its own.
ask() {
  key=$(api governance/virtual-keys | jq -re '.virtual_keys[] | select(.name == "Kept app") | .value') || { echo "the key of the app is gone" >&2; exit 1; }
  docker exec "$bifrost" timeout 60 nc -l -p 8099 -e sh -c "$provider" >"$work/sent" 2>&1 &
  sleep 2
  answer=$(curl -sS -m 60 "$url/v1/chat/completions" -H "Authorization: Bearer $key" -H "Content-Type: application/json" \
    --data "{\"model\": \"kept-provider/kept-model\", \"messages\": [{\"role\": \"user\", \"content\": \"$1\"}]}")
  echo "$answer" | jq -e '.choices[0].message.content == "Kept answer"' >/dev/null || { echo "the provider does not answer: $answer; it was sent: $(cat "$work/sent")" >&2; exit 1; }
  grep -qi "^authorization: bearer kept-secret" "$work/sent" || { echo "the key of the provider is gone: $(cat "$work/sent")" >&2; exit 1; }
}
api session/login --data "{\"username\": \"$user\", \"password\": \"$password\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api providers --data '{"provider": "kept-provider", "network_config": {"base_url": "http://127.0.0.1:8099", "allow_private_network": true},
    "custom_provider_config": {"base_provider_type": "openai", "allowed_requests": {"chat_completion": true}}}' >/dev/null
  api providers/kept-provider/keys --data '{"name": "Kept key", "value": "kept-secret", "models": ["*"], "weight": 1}' >/dev/null
  api governance/virtual-keys --data '{"name": "Kept app", "provider_configs": [{"provider": "kept-provider", "allowed_models": ["*"], "key_ids": ["*"]}]}' >/dev/null
  ask "Kept question"
  for _ in $(seq 30); do
    api logs | grep -q "Kept question" && break
    sleep 2
  done
  ;;
verify)
  ask "New question"
  api "logs?limit=50" | grep -q "Kept question" || { echo "the log is gone: $(api logs | cut -c1-600)" >&2; exit 1; }
  ;;
esac
