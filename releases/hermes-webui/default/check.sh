#!/bin/sh
# A conversation, a project, a workspace file, the agent's memory, a scheduled job and a provider's key, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-hermes-webui-1" printenv HERMES_WEBUI_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
json auth/login --data "{\"password\": \"$password\"}" | jq -e .ok >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  id=$(json session/import --data '{"title": "Kept conversation", "messages": [{"role": "user", "content": "Kept question"}, {"role": "assistant", "content": "Kept answer"}]}' | jq -re .session.session_id)
  json projects/create --data '{"name": "Kept project"}' | jq -e .ok >/dev/null
  echo "Kept file" | api workspace/upload -F "session_id=$id" -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  json memory/write --data '{"section": "memory", "content": "Kept memory"}' | jq -e .ok >/dev/null
  json crons/create --data '{"name": "Kept job", "prompt": "Kept prompt", "schedule": "0 9 1 1 *"}' | jq -e .ok >/dev/null
  json providers --data '{"provider": "openrouter", "api_key": "Kept-by-Deplo-2026"}' | jq -e .ok >/dev/null
  ;;
verify)
  id=$(api sessions | jq -re '.sessions[] | select(.title == "Kept conversation") | .session_id') || { echo "the conversation is gone" >&2; exit 1; }
  api "session?session_id=$id" | jq -e 'any(.session.messages[]; .content == "Kept answer")' >/dev/null || { echo "its messages are gone" >&2; exit 1; }
  api projects | jq -e 'any(.projects[]; .name == "Kept project")' >/dev/null || { echo "the project is gone" >&2; exit 1; }
  [ "$(api "file/raw?session_id=$id&path=kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  api memory | jq -e '.memory | contains("Kept memory")' >/dev/null || { echo "the memory is gone" >&2; exit 1; }
  api crons | jq -e 'any(.jobs[]; .name == "Kept job" and .prompt == "Kept prompt")' >/dev/null || { echo "the job is gone" >&2; exit 1; }
  api providers | jq -e 'any(.providers[]; .id == "openrouter" and .has_key)' >/dev/null || { echo "the provider's key is gone" >&2; exit 1; }
  # The app never shows a key again: this is the file the agent reads it from.
  docker exec "$3-hermes-webui-agent-1" grep -q "Kept-by-Deplo-2026" /opt/data/.env || { echo "the provider's key lost its value" >&2; exit 1; }
  ;;
esac
