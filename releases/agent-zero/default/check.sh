#!/bin/sh
# A project with its instructions, a file in its workspace and a provider's API key, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -b "$jar" -c "$jar" -H "X-CSRF-Token: ${csrf:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "api/$path" -H "Content-Type: application/json" "$@"
}
# The page answers before the app behind it does.
for _ in $(seq 60); do
  api login -o /dev/null -d username=admin --data-urlencode "password=$(docker exec "$3-agent-zero-1" printenv AUTH_PASSWORD)" 2>/dev/null || true
  csrf=$(json csrf_token 2>/dev/null | jq -re .token) && break
  sleep 2
done
[ -n "$csrf" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  json projects --data '{"action": "create", "project": {"name": "kept", "title": "Kept project", "description": "Kept text", "instructions": "Kept instructions", "color": "", "git_url": ""}}' | jq -e .ok >/dev/null
  printf 'Kept file' | api api/upload_work_dir_files -F path=a0/usr/projects/kept -F "files[]=@-;filename=kept.txt" | jq -e '.successful == ["kept.txt"]' >/dev/null
  json settings_set --data '{"settings": {"api_keys": {"openai": "Kept-by-Deplo-2026"}}}' >/dev/null
  ;;
verify)
  json projects --data '{"action": "load", "name": "kept"}' | jq -e '.data.title == "Kept project" and .data.instructions == "Kept instructions"' >/dev/null || { echo "the project is gone" >&2; exit 1; }
  [ "$(api "api/download_work_dir_file?path=/a0/usr/projects/kept/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  api "api/download_work_dir_file?path=/a0/usr/.env" | grep -q '^API_KEY_OPENAI=Kept-by-Deplo-2026$' || { echo "the API key is gone" >&2; exit 1; }
  ;;
esac
