#!/bin/sh
# A memory synced from a computer, with its session, and a project whose sync the administrator paused.
set -eu
url=$2
box=$3-engram-1
variable() { docker inspect "$box" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n "s/^$1=//p"; }
token=$(variable ENGRAM_CLOUD_TOKEN)
admin=$(variable ENGRAM_CLOUD_ADMIN)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/sync/mutations/$path" "$@"
}
page() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/dashboard/$path" "$@"
}
page login -o /dev/null --data-urlencode "token=$admin"
page admin/projects >/dev/null || { echo "cannot sign in" >&2; exit 1; }
session() {
  echo "{\"project\": \"$1\", \"entity\": \"session\", \"entity_key\": \"$1-session\", \"op\": \"upsert\",
    \"payload\": {\"id\": \"$1-session\", \"project\": \"$1\", \"directory\": \"/home/keeper/$1\", \"started_at\": \"2026-01-05 09:00:00\"}}"
}
case $1 in
seed)
  api push --data "{\"entries\": [$(session kept), $(session kept-paused), {\"project\": \"kept\", \"entity\": \"observation\", \"entity_key\": \"kept-memory\", \"op\": \"upsert\",
    \"payload\": {\"sync_id\": \"kept-memory\", \"session_id\": \"kept-session\", \"type\": \"decision\", \"title\": \"Kept memory\", \"content\": \"Kept text\",
    \"scope\": \"project\", \"revision_count\": 1, \"duplicate_count\": 1, \"created_at\": \"2026-01-05 09:00:00\", \"updated_at\": \"2026-01-05 09:00:00\"}}]}" >/dev/null
  page admin/projects/kept-paused/sync -o /dev/null -d enabled=false -d "reason=Kept reason"
  ;;
verify)
  api "pull?since_seq=0" | jq -e 'any(.mutations[]; .entity_key == "kept-memory" and (.payload | if type == "string" then fromjson else . end).content == "Kept text")' >/dev/null ||
    { echo "a computer no longer gets the memory: $(api "pull?since_seq=0")" >&2; exit 1; }
  page observations/kept/kept-session/kept-memory | grep -q "Kept text" || { echo "the memory is gone from the dashboard" >&2; exit 1; }
  [ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $token" "$url/sync/mutations/push" --data "{\"entries\": [$(session kept-paused)]}")" = 409 ] ||
    { echo "the paused project syncs again" >&2; exit 1; }
  ;;
esac
