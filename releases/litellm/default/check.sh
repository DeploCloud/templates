#!/bin/sh
# A model with its provider's key and a key for a teammate, through the app's own API. The model answers a fixed text.
set -eu
master=$(docker exec "$3-litellm-1" printenv LITELLM_MASTER_KEY)
url=$2
kept=sk-kept-by-deplo-2026
api() {
  key=$1 path=$2
  shift 2
  curl -fsS -m 60 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  api "$master" model/new --data '{
    "model_name": "kept-model", "litellm_params": {"model": "openai/gpt-4o", "api_key": "sk-kept-provider-key", "mock_response": "Kept answer"}
  }' >/dev/null
  api "$master" key/generate --data "{\"key\": \"$kept\", \"key_alias\": \"Kept key\", \"models\": [\"kept-model\"], \"max_budget\": 5}" >/dev/null
  ;;
verify)
  api "$master" "key/info?key=$kept" | jq -e '.info | .key_alias == "Kept key" and .max_budget == 5' >/dev/null || { echo "the teammate's key is gone" >&2; exit 1; }
  # It loads its models a moment after the start.
  for _ in $(seq 20); do
    answer=$(api "$kept" v1/chat/completions --data '{"model": "kept-model", "messages": [{"role": "user", "content": "Kept?"}]}' 2>/dev/null | jq -re '.choices[0].message.content') && break
    sleep 3
  done
  [ "${answer:-}" = "Kept answer" ] || { echo "the model is gone" >&2; exit 1; }
  ;;
esac
