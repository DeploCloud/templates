#!/bin/sh
# The first account, a project with a file, an agent with an action of its own, and the key of an AI provider, through
# the app's own API. The provider is this script, in the app's container: it hears the key when the app calls it.
set -eu
url=$2
server=$3-onyx-api-1
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 90 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  api auth/login -d username=keeper@example.com -d password=Kept-by-Deplo-2026 >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
base=http://127.0.0.1:9191/v1
provider="\"provider\": \"openai\", \"api_base\": \"$base\""
listen='
import http.server, sys
class Provider(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        print(self.headers.get("Authorization"), flush=True)
        self.send_response(401)
        self.end_headers()
server = http.server.HTTPServer(("127.0.0.1", 9191), Provider)
server.timeout = 60
server.handle_request()
'
case $1 in
seed)
  json auth/register --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  json "admin/llm/provider?is_creation=true" -X PUT --data "{\"name\": \"Kept provider\", $provider, \"api_key\": \"kept-secret\", \"api_key_changed\": true,
    \"model_configurations\": [{\"name\": \"kept-model\", \"is_visible\": true}]}" >/dev/null
  project=$(api "user/projects/create?name=Kept%20project" -X POST | jq -re .id)
  file=$(printf 'Kept file' | api user/projects/file/upload -F "project_id=$project" -F "files=@-;filename=kept.txt;type=text/plain" | jq -re '.user_files[0].id')
  for _ in $(seq 60); do
    [ "$(api "user/projects/file/$file" | jq -r .status)" != COMPLETED ] || break
    sleep 2
  done
  action=$(json admin/tool/custom --data '{"name": "Kept action", "description": "Kept text", "passthrough_auth": false, "custom_headers": [{"key": "X-Kept", "value": "kept-secret"}],
    "definition": {"openapi": "3.1.0", "info": {"title": "Kept action", "description": "Kept text", "version": "1.0.0"}, "servers": [{"url": "https://kept.example.com"}],
      "paths": {"/kept": {"get": {"operationId": "getKept", "summary": "Kept text", "responses": {"200": {"description": "Kept"}}}}}}}' | jq -re .id)
  json persona --data "{\"name\": \"Kept agent\", \"description\": \"Kept text\", \"system_prompt\": \"Kept instructions\", \"task_prompt\": \"\",
    \"document_set_ids\": [], \"tool_ids\": [$action], \"is_public\": false, \"datetime_aware\": true, \"user_file_ids\": [\"$file\"]}" >/dev/null
  ;;
verify)
  login
  project=$(api user/projects | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  file=$(api "user/projects/files/$project" | jq -re '.[] | select(.name == "kept.txt" and .status == "COMPLETED") | .file_id') || { echo "its file is not listed: $(api "user/projects/files/$project")" >&2; exit 1; }
  [ "$(api "chat/file/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  agent=$(api persona | jq -re '.[] | select(.name == "Kept agent") | .id') || { echo "the agent is gone" >&2; exit 1; }
  api "persona/$agent" | jq -e '.system_prompt == "Kept instructions"' >/dev/null || { echo "the agent lost its instructions" >&2; exit 1; }
  action=$(api tool/openapi | jq -re '.[] | select(.name == "Kept action" and (.custom_headers | length) == 1) | .id') || { echo "the action is gone, or its header" >&2; exit 1; }
  api "persona/$agent" | jq -e --argjson id "$action" 'any(.tools[]; .id == $id)' >/dev/null || { echo "the agent lost its action" >&2; exit 1; }
  id=$(api admin/llm/provider | jq -re '(.providers? // .)[] | select(.name == "Kept provider") | .id') || { echo "the provider is gone" >&2; exit 1; }
  heard=$(mktemp)
  trap 'rm -f "$jar" "$heard"' EXIT
  docker exec "$server" timeout 90 python -c "$listen" >"$heard" 2>/dev/null &
  listener=$!
  sleep 2
  json admin/llm/test --data "{\"id\": $id, $provider, \"model\": \"kept-model\", \"api_key_changed\": false, \"custom_config_changed\": false}" >"$jar.test" 2>&1 || true
  wait "$listener" || true
  grep -q "Bearer kept-secret" "$heard" || { echo "the provider's key is gone: $(cat "$heard" "$jar.test")" >&2; exit 1; }
  rm -f "$jar.test"
  ;;
esac
