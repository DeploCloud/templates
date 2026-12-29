#!/bin/sh
# A second, tiny model next to the app's own one, downloaded with the app's own command. The chats live in the browser.
set -eu
app=$3-llama-cpp-1
key=$(docker exec "$app" printenv LLAMA_API_KEY)
url=$2
download() {
  docker exec "$app" env -u LLAMA_ARG_HF_REPO /app/llama download -hf ggml-org/test-model-stories260K "$@"
}
case $1 in
seed)
  download >/dev/null
  ;;
verify)
  download --offline >/dev/null || { echo "the model is gone" >&2; exit 1; }
  curl -fsS -m 120 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/v1/chat/completions" \
    --data '{"max_tokens": 8, "messages": [{"role": "user", "content": "Say hello"}]}' | jq -e '.choices[0].message.content | length > 0' >/dev/null || { echo "the app's own model does not answer" >&2; exit 1; }
  ;;
esac
