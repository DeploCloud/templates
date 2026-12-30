#!/bin/sh
# A pipeline, a file and a secret with its value, through the app's own API.
set -eu
url=$2
# The client id the app's own web page sends with every call: the same for everybody, not a secret.
client=zkWlN0PkIKSN0C11CfUHUj84OT5XOJ6tDZ6bDRO2
password=$(docker exec "$3-mage-ai-1" printenv DEFAULT_OWNER_PASSWORD)
# The app answers 200 to a call it refuses too.
api() {
  path=$1
  shift
  answer=$(curl -fsS -m 60 -H "X-API-KEY: $client" -H "Content-Type: application/json" ${token:+-b "oauth_token=$token"} "$url/api/$path" "$@") || return 1
  if printf %s "$answer" | jq -e 'has("error")' >/dev/null; then
    printf '%s\n' "$answer" | cut -c1-300 >&2
    return 1
  fi
  printf %s "$answer"
}
login() { api sessions --data "{\"session\": {\"email\": \"admin@admin.com\", \"password\": \"$1\"}}" | jq -re .session.token; }
token=$(login "$password") || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api pipelines --data '{"pipeline": {"name": "kept pipeline", "type": "python", "description": "Kept text"}}' >/dev/null
  api files --data '{"file": {"dir_path": "", "name": "kept.txt"}}' >/dev/null
  api file_contents/kept.txt -X PUT --data '{"file_content": {"content": "Kept file"}}' >/dev/null
  api secrets --data '{"secret": {"name": "kept_secret", "value": "Kept-by-Deplo-2026"}}' >/dev/null
  ;;
verify)
  api pipelines/kept_pipeline | jq -e '.pipeline | .name == "kept pipeline" and .description == "Kept text"' >/dev/null || { echo "the pipeline is gone" >&2; exit 1; }
  api file_contents/kept.txt | jq -e '.file_content.content == "Kept file"' >/dev/null || { echo "the file is gone" >&2; exit 1; }
  api secrets | jq -e 'any(.secrets[]; .name == "kept_secret")' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  # The API never shows the value: a file of a pipeline reads it like this.
  value=$(docker exec -w /home/src/default_repo "$3-mage-ai-1" python -c 'from mage_ai.orchestration.db import db_connection; db_connection.start_session(); from mage_ai.data_preparation.shared.secrets import get_secret_value; print("value", get_secret_value("kept_secret"))' | sed -n 's/^value //p')
  [ "$value" = Kept-by-Deplo-2026 ] || { echo "the secret lost its value" >&2; exit 1; }
  ;;
esac
