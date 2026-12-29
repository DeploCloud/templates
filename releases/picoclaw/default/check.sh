#!/bin/sh
# The first password, a skill and a model with its key, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
json="Content-Type: application/json"
login() { api auth/login -H "$json" --data '{"password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  api auth/setup -H "$json" --data '{"password": "Kept-by-Deplo-2026", "confirm": "Kept-by-Deplo-2026"}' >/dev/null
  login
  printf -- '---\nname: kept-skill\ndescription: Kept text\n---\nKept words\n' | api skills/import -F "file=@-;filename=kept-skill.md;type=text/markdown" >/dev/null
  api models -H "$json" --data '{"model_name": "kept", "model": "openai/kept-model", "api_base": "https://llm.example.com/v1", "api_key": "kept-secret-2026"}' >/dev/null
  ;;
verify)
  login
  api skills/kept-skill | jq -e '.description == "Kept text" and (.content | contains("Kept words"))' >/dev/null || { echo "the skill is gone" >&2; exit 1; }
  # It shows the ends of a key.
  api models | jq -e '.models[] | select(.model_name == "kept" and .api_base == "https://llm.example.com/v1" and .api_key == "kep****2026")' >/dev/null || { echo "the model or its key is gone" >&2; exit 1; }
  ;;
esac
