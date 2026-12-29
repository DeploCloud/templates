#!/bin/sh
# A renamed conversation, a task, a scheduled job, a memory and a file, through the app's own API. The app keeps the
# conversation's new name in its own folder, not in the agent's, and shows it in the search. The question goes to
# openrouter.ai, which refuses the made-up key: it stays in the conversation all the same.
set -eu
[ "$1" != inputs ] || { echo "OPENROUTER_API_KEY=sk-or-v1-kept"; exit; }
url=$2
password=$(docker exec "$3-hermes-workspace-1" printenv HERMES_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 90 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
api auth --data "{\"password\": \"$password\"}" | jq -e .ok >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api files --data '{"action": "write", "path": "kept.txt", "content": "Kept file"}' >/dev/null
  api memory/write --data '{"path": "memory/kept.md", "content": "Kept memory"}' >/dev/null
  api hermes-tasks --data '{"title": "Kept task", "description": "Kept text"}' >/dev/null
  api claude-jobs --data '{"name": "Kept job", "prompt": "Kept prompt", "schedule": "0 9 1 1 *"}' >/dev/null
  api send-stream --data '{"sessionKey": "new", "friendlyId": "new", "message": "Kept question"}' >/dev/null
  id=$(api "sessions/search?q=Kept%20question" | jq -re '.results[0].key')
  api sessions -X PATCH --data "{\"sessionKey\": \"$id\", \"label\": \"Kept title\"}" >/dev/null
  ;;
verify)
  api "sessions/search?q=Kept%20title" | jq -e 'any(.results[]; .title == "Kept title")' >/dev/null || { echo "the conversation lost its name" >&2; exit 1; }
  for id in $(api sessions | jq -r '.sessions[].key'); do
    ! api "history?sessionKey=$id" | jq -e 'any(.messages[]; .role == "user" and (.content[0].text | contains("Kept question")))' >/dev/null || kept=$id
  done
  [ -n "${kept:-}" ] || { echo "the conversation is gone: $(api sessions | jq -c .)" >&2; exit 1; }
  api hermes-tasks | jq -e 'any(.tasks[]; .title == "Kept task" and .description == "Kept text")' >/dev/null || { echo "the task is gone" >&2; exit 1; }
  api "claude-jobs?profiles=active" | jq -e 'any(.jobs[]; .name == "Kept job" and .prompt == "Kept prompt")' >/dev/null || { echo "the job is gone" >&2; exit 1; }
  api "memory/read?path=memory/kept.md" | jq -e '.content == "Kept memory"' >/dev/null || { echo "the memory is gone" >&2; exit 1; }
  api "files?action=read&path=kept.txt" | jq -e '.content == "Kept file"' >/dev/null || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
