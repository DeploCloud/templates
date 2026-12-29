#!/bin/sh
# A conversation, a stored secret and a project file, through the app's own API.
set -eu
url=$2
key=$(docker exec "$3-openhands-1" printenv LOCAL_BACKEND_API_KEY)
id=2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Session-API-Key: $key" "$url/api/$path" "$@"
}
case $1 in
seed)
  api conversations -H "Content-Type: application/json" --data "{
    \"conversation_id\": \"$id\", \"workspace\": {\"working_dir\": \"/projects\"}, \"autotitle\": false,
    \"agent_settings\": {\"llm\": {\"model\": \"openai/kept\", \"api_key\": \"kept\"}},
    \"initial_message\": {\"role\": \"user\", \"content\": [{\"type\": \"text\", \"text\": \"Kept question\"}], \"run\": false}
  }" >/dev/null
  api settings/secrets -X PUT -H "Content-Type: application/json" --data '{"name": "KEPT_KEY", "value": "kept-secret"}' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  api "file/upload?path=/projects/kept.txt" -F "file=@$file;filename=kept.txt" >/dev/null
  ;;
verify)
  api "conversations/$id/events/search" | jq -e 'any(.items[]; any(.llm_message.content[]?; .text == "Kept question"))' >/dev/null || { echo "the conversation is gone" >&2; exit 1; }
  [ "$(api settings/secrets/KEPT_KEY)" = kept-secret ] || { echo "the secret is gone" >&2; exit 1; }
  [ "$(api "file/download?path=/projects/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
