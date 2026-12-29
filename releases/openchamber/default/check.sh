#!/bin/sh
# A project with a file, a chat in it, a snippet, a skill and the name for commits, through the app's own API. The
# file holds the server's own SSH key: with another one no Git host would know it any more.
set -eu
url=$2
app=$3-openchamber-1
folder=/home/openchamber/workspaces/kept
password=$(docker exec "$app" printenv OPENCHAMBER_UI_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
api auth/session --data "{\"password\": \"$password\"}" | jq -e .authenticated >/dev/null || { echo "cannot log in" >&2; exit 1; }
# The agent starts after the page.
for _ in $(seq 60); do
  ! api "api/session?directory=$folder" >/dev/null 2>&1 || break
  sleep 2
done
key=$(docker exec "$app" cat /home/openchamber/.ssh/id_ed25519.pub)
case $1 in
seed)
  docker exec "$app" git init -q "$folder"
  api api/config/settings -X PUT --data "{\"projects\": [{\"id\": \"kept\", \"path\": \"$folder\", \"label\": \"Kept project\"}], \"activeProjectId\": \"kept\"}" >/dev/null
  api "api/fs/write?directory=$folder" --data "{\"path\": \"$folder/kept.txt\", \"content\": \"$key\"}" >/dev/null
  api "api/session?directory=$folder" --data "{\"title\": \"Kept chat\", \"location\": {\"directory\": \"$folder\"}}" >/dev/null
  api api/config/snippets/kept --data '{"content": "Kept text"}' >/dev/null
  api api/config/skills/kept-skill --data '{"scope": "user", "source": "agents", "description": "Kept skill", "instructions": "Kept text"}' >/dev/null
  # As typed in the app's own terminal.
  docker exec "$app" git config --global user.name "Kept Keeper"
  ;;
verify)
  api api/config/settings | jq -e --arg folder "$folder" 'any(.projects[]?; .path == $folder and .label == "Kept project")' >/dev/null || { echo "the project is gone" >&2; exit 1; }
  [ "$(api "api/fs/read?directory=$folder&path=$folder/kept.txt")" = "$key" ] || { echo "its file or the SSH key is gone" >&2; exit 1; }
  api "api/session?directory=$folder" | jq -e 'any(.. | objects; .title? == "Kept chat")' >/dev/null || { echo "the chat is gone: $(api "api/session?directory=$folder")" >&2; exit 1; }
  api api/config/snippets/kept | jq -e '.content == "Kept text"' >/dev/null || { echo "the snippet is gone" >&2; exit 1; }
  api api/config/skills/kept-skill | jq -e '.exists and .source == "agents"' >/dev/null || { echo "the skill is gone" >&2; exit 1; }
  api api/git/global-identity | jq -e '.userName == "Kept Keeper"' >/dev/null || { echo "the name for commits is gone" >&2; exit 1; }
  ;;
esac
