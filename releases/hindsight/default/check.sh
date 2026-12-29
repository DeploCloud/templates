#!/bin/sh
# A bank with a rule and a memory, through the app's own pages.
set -eu
[ "$1" != inputs ] || { echo "HINDSIGHT_API_LLM_API_KEY=not-a-key"; exit; }
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 120 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
api auth/login --data "{\"key\": \"$(docker exec "$3-hindsight-1" printenv HINDSIGHT_CP_ACCESS_KEY)\"}" >/dev/null
case $1 in
seed)
  api banks --data '{"bank_id": "kept"}' >/dev/null
  api banks/kept/directives --data '{"name": "Kept rule", "content": "Kept text"}' >/dev/null
  # Kept word for word, a memory needs no language model.
  api banks/kept/config -X PATCH --data '{"updates": {"retain_extraction_mode": "chunks"}}' >/dev/null
  api memories/retain --data '{"bank_id": "kept", "items": [{"content": "Kept memory of the keeper"}]}' >/dev/null
  ;;
verify)
  api banks/kept/directives | jq -e 'any(.items[]; .name == "Kept rule" and .content == "Kept text")' >/dev/null || { echo "the rule is gone" >&2; exit 1; }
  api "list?bank_id=kept" | jq -e 'any(.items[]; .text | contains("Kept memory of the keeper"))' >/dev/null || { echo "the memory is gone" >&2; exit 1; }
  ;;
esac
