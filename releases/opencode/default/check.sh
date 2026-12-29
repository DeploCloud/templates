#!/bin/sh
# A session with its messages, a provider key and a file in the workspace, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-opencode-1" printenv OPENCODE_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -g -u "opencode:$password" -H "Content-Type: ${type:-application/json}" "$url/api/$path" "$@"
}
case $1 in
seed)
  info=$(api session --data '{"title": "Kept session", "location": {"directory": "/workspace"}}' | jq -ce '.data | .id = "ses_kept"')
  api experimental/session/import --data "{\"info\": $info, \"messages\": [{\"id\": \"msg_kept\", \"type\": \"user\", \"text\": \"Kept question\", \"time\": {\"created\": 1}}]}" >/dev/null
  api credential --data '{"integrationID": "openai", "label": "Kept key", "value": {"type": "key", "key": "kept-secret"}}' >/dev/null
  type=application/octet-stream
  api "experimental/fs/write?path=kept.txt&location[directory]=/workspace" --data-binary "Kept file" >/dev/null
  ;;
verify)
  api experimental/session/ses_kept/export | jq -e '.data | .info.title == "Kept session" and any(.messages[]; .text == "Kept question")' >/dev/null ||
    { echo "the session is gone" >&2; exit 1; }
  api credential | jq -e 'any(.data[]; .label == "Kept key" and .value.key == "kept-secret")' >/dev/null || { echo "the provider key is gone" >&2; exit 1; }
  [ "$(api "fs/read/kept.txt?location[directory]=/workspace")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
