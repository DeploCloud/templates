#!/bin/sh
# A provider with its key, a model group and a key for a coding tool, proved by a question that goes through all three.
# The provider is this script, in the app's container.
set -eu
url=$2
box=$3-9router-1
password=$(docker exec "$box" printenv INITIAL_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
jq -n --arg password "$password" '{$password}' | api api/auth/login --data @- >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  node=$(api api/provider-nodes --data '{"name": "Kept provider", "prefix": "kept", "apiType": "chat", "baseUrl": "http://127.0.0.1:9999/v1"}' | jq -re .node.id)
  api api/providers --data "{\"provider\": \"$node\", \"name\": \"Kept account\", \"apiKey\": \"kept-secret\"}" >/dev/null
  api api/combos --data '{"name": "kept-group", "models": ["kept/kept-model"]}' >/dev/null
  api api/keys --data '{"name": "Kept tool"}' >/dev/null
  ;;
verify)
  key=$(api api/keys | jq -re '.keys[] | select(.name == "Kept tool") | .key') || { echo "the key of the tool is gone" >&2; exit 1; }
  # It answers with the model and the key it was asked with, once.
  docker exec -d "$box" node -e 'const server = require("http").createServer((request, response) => {
    let body = "";
    request.on("data", (more) => body += more).on("end", () => {
      const { model } = JSON.parse(body);
      response.setHeader("Content-Type", "application/json");
      response.end(JSON.stringify({ id: "kept", object: "chat.completion", created: 1, model, usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 },
        choices: [{ index: 0, finish_reason: "stop", message: { role: "assistant", content: `${model} ${request.headers.authorization}` } }] }));
    });
  }).listen(9999, "127.0.0.1"); setTimeout(() => process.exit(), 20000);'
  sleep 2
  answer=$(curl -sS -m 30 "$url/v1/chat/completions" -H "Authorization: Bearer $key" -H "Content-Type: application/json" \
    --data '{"model": "kept-group", "stream": false, "messages": [{"role": "user", "content": "Kept question"}]}')
  echo "$answer" | jq -e '.choices[0].message.content == "kept-model Bearer kept-secret"' >/dev/null || { echo "the provider, its key or the group is gone: $answer" >&2; exit 1; }
  ;;
esac
