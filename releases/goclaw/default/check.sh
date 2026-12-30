#!/bin/sh
# An agent, a skill, a file in the storage and an encrypted variable, through the app's own API.
set -eu
url=$2
token=$(docker exec "$3-goclaw-1" printenv GOCLAW_GATEWAY_TOKEN)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" -H "X-GoClaw-User-Id: system" "$url/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  json agents --data '{"agent_key": "kept", "display_name": "Kept agent", "provider": "openai", "model": "gpt-5"}' >/dev/null
  printf -- '---\nname: Kept skill\ndescription: Kept text\n---\n\nKept instructions\n' >"$work/SKILL.md"
  printf 'Kept file' >"$work/kept.txt"
  (cd "$work" && python3 -m zipfile -c kept.zip SKILL.md kept.txt)
  api skills/upload -F "file=@$work/kept.zip;type=application/zip" >/dev/null
  api "storage/files?path=kept" -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  json cli-credentials --data '{"binary_name": "kept", "description": "Kept tool", "env": {"KEPT_KEY": {"kind": "value", "value": "kept-secret"}}, "enabled": true}' >/dev/null
  ;;
verify)
  api agents | jq -e '.agents[] | select(.agent_key == "kept" and .display_name == "Kept agent")' >/dev/null || { echo "the agent is gone" >&2; exit 1; }
  skill=$(api skills | jq -re '.skills[] | select(.slug == "kept-skill" and .description == "Kept text") | .id') || { echo "the skill is gone" >&2; exit 1; }
  api "skills/$skill/files/kept.txt" | jq -e '.content == "Kept file"' >/dev/null || { echo "the skill lost its file" >&2; exit 1; }
  [ "$(api "storage/files/kept/kept.txt?raw=true")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  api cli-credentials | jq -e '.items[] | select(.binary_name == "kept") | .env.KEPT_KEY.value == "kept-secret"' >/dev/null || { echo "the variable is gone" >&2; exit 1; }
  ;;
esac
