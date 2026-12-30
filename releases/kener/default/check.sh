#!/bin/sh
# An account and its API key, a monitor with its picture and a day of history, and an incident, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
sign() {
  form=$1
  shift
  curl -fsS -m 60 -o /dev/null -c "$jar" "$url/account/signin?/$form" --data-urlencode email=keeper@example.com --data-urlencode password=Kept-by-Deplo-2026 "$@"
  grep -q kener-user "$jar" || { echo "cannot log in" >&2; exit 1; }
}
manage() { curl -fsS -m 60 -b "$jar" -H "Content-Type: application/json" "$url/manage/api" --data "$1"; }
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/api/v4/$path" "$@"
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  sign signup -d name=Keeper
  key=$(manage '{"action": "createNewApiKey", "data": {"name": "Kept key"}}' | jq -re .apiKey)
  image=$(api images --data "{\"base64\": \"$picture\", \"mime_type\": \"image/png\", \"file_name\": \"kept.png\"}" | jq -re .image.url)
  api monitors --data "{\"tag\": \"kept\", \"name\": \"Kept monitor\", \"description\": \"Kept text\", \"image\": \"$image\", \"monitor_type\": \"NONE\"}" >/dev/null
  api monitors/kept/data -X PATCH --data '{"start_ts": 1767225600, "end_ts": 1767312000, "status": "DOWN", "latency": 77}' >/dev/null
  # The incident holds the key, for the next time.
  api incidents --data "{\"title\": \"Kept incident $key\", \"start_date_time\": 1767225600, \"monitors\": [{\"monitor_tag\": \"kept\", \"impact\": \"DOWN\"}]}" >/dev/null
  ;;
verify)
  sign login
  key=$(manage '{"action": "getIncidents", "data": {"page": 1, "limit": 100, "filter": {"status": "ALL"}}}' | grep -o 'Kept incident kener_[0-9a-f]*' | head -n 1 | cut -d ' ' -f 3)
  [ -n "$key" ] || { echo "the incident is gone" >&2; exit 1; }
  image=$(api monitors/kept | jq -re '.monitor | select(.name == "Kept monitor" and .description == "Kept text") | .image') || { echo "the monitor or its key is gone" >&2; exit 1; }
  type=$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$url/${image#/}") || { echo "its picture is gone" >&2; exit 1; }
  case $type in image/*) ;; *) echo "its picture is gone: $type" >&2; exit 1 ;; esac
  api "monitors/kept/data?start_ts=1767225600&end_ts=1767312000" | jq -e '.data | length == 1440 and all(.[]; .status == "DOWN" and .latency == 77)' >/dev/null || { echo "its history is gone" >&2; exit 1; }
  ;;
esac
