#!/bin/sh
# An assistant with a file and a memory, and the key of its model's provider, through the app's own API. The provider is
# this script, in the sign-in container: it answers only who sends that key.
set -eu
url=$2
password=$(docker exec "$3-sign-in-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -u "admin:$password" -H "Content-Type: application/json" "$url/$path" "$@"
}
provider='answer="HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
size=0
while read -r line && [ ${#line} -gt 1 ]; do
  case $line in
  [Aa]uthorization:*kept-secret*) answer="" ;;
  [Cc]ontent-[Ll]ength:*) size=$(echo "$line" | tr -dc 0-9) ;;
  esac
done
head -c "$size" >/dev/null
body="{\"id\": \"kept\", \"object\": \"chat.completion\", \"created\": 1, \"model\": \"kept-model\", \"choices\": [{\"index\": 0, \"message\": {\"role\": \"assistant\", \"content\": \"Kept answer\"}, \"finish_reason\": \"stop\"}], \"usage\": {\"prompt_tokens\": 1, \"completion_tokens\": 1, \"total_tokens\": 2}}"
[ -n "$answer" ] || answer="HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ${#body}\r\nConnection: close\r\n\r\n$body"
printf "$answer"'
case $1 in
seed)
  answer=$(api api/quickstart/apply --data '{
    "model_provider": {"mode": "fresh", "value": {"provider_type": "custom", "alias": "kept", "model": "kept-model", "fields": {"uri": "http://sign-in:8099/v1", "api_key": "kept-secret"}}},
    "risk_profile": {"mode": "fresh", "value": "balanced"}, "runtime_profile": {"mode": "fresh", "value": "tight"}, "memory": {"mode": "fresh", "value": "sqlite"}, "channels": [],
    "agent": {"name": "keeper", "system_prompt": "Kept character", "personality_file": null, "personality_files": [{"filename": "USER.md", "content": "Kept file"}]}
  }')
  echo "$answer" | jq -e '.kind == "applied"' >/dev/null || { echo "no assistant: $answer" >&2; exit 1; }
  # It starts again with the new assistant.
  for _ in $(seq 30); do
    sleep 2
    api api/memory --data '{"key": "kept", "content": "Kept memory", "agent": "keeper"}' >/dev/null 2>&1 && exit 0
  done
  api api/memory --data '{"key": "kept", "content": "Kept memory", "agent": "keeper"}' >&2
  exit 1
  ;;
verify)
  api "api/personality/USER.md?agent=keeper" | jq -e '.content == "Kept file"' >/dev/null || { echo "the assistant's file is gone" >&2; exit 1; }
  api "api/memory?agent=keeper" | jq -e 'any(.entries[]; .key == "kept" and .content == "Kept memory")' >/dev/null || { echo "the memory is gone" >&2; exit 1; }
  docker exec -d "$3-sign-in-1" timeout 100 nc -lk -p 8099 -e sh -c "$provider"
  sleep 1
  answer=$(api "webhook?agent=keeper" --data '{"message": "Kept question"}') || { echo "the assistant does not answer: $answer" >&2; exit 1; }
  echo "$answer" | jq -e '.response | contains("Kept answer")' >/dev/null || { echo "the provider refuses its key: $answer" >&2; exit 1; }
  ;;
esac
