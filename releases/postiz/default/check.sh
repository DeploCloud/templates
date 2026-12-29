#!/bin/sh
# An account with a channel and its key, a picture and a post scheduled for later, through the app's own API.
set -eu
url=$2
headers=$(mktemp)
trap 'rm -f "$headers"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 90 -D "$headers" -H "auth: ${auth:-}" "$url/api/$path" "$@"
}
session() {
  auth=$(grep -io '^set-cookie: auth=[^;]*' "$headers" | cut -d = -f 2-)
}
json="Content-Type: application/json"
# The page answers before the API behind it does.
for _ in $(seq 60); do
  case $(curl -s -m 10 -o /dev/null -w '%{http_code}' "$url/api/auth/can-register") in 5* | 000) sleep 2 ;; *) break ;; esac
done
case $1 in
seed)
  api auth/register -H "$json" --data '{"provider": "LOCAL", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "company": "Kept company"}' >/dev/null
  session
  media=$(echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    api media/upload-server -F "file=@-;filename=kept.png;type=image/png" | jq -ce '{id, path}')
  state=$(api integrations/social/nostr | jq -re .url)
  # A new key every time: the channel is nobody's.
  code=$(printf '{"password": "%s"}' "$(openssl rand -hex 32)" | base64 -w 0)
  api integrations/social-connect/nostr -H "$json" --data "{\"state\": \"$state\", \"code\": \"$code\", \"timezone\": \"0\", \"confirmed\": true}" >/dev/null
  channel=$(api integrations/list | jq -re '.integrations[0].id')
  api posts -H "$json" --data "{\"type\": \"schedule\", \"shortLink\": false, \"date\": \"2099-01-04T10:00:00.000Z\", \"tags\": [], \"posts\": [
    {\"integration\": {\"id\": \"$channel\"}, \"settings\": {\"__type\": \"nostr\"}, \"value\": [{\"content\": \"<p>Kept post</p>\", \"image\": [$media]}]}
  ]}" >/dev/null
  ;;
verify)
  api auth/login -H "$json" --data '{"provider": "LOCAL", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  session
  api integrations/list | jq -e '.integrations[] | select(.identifier == "nostr" and .disabled == false)' >/dev/null || { echo "the channel is gone" >&2; exit 1; }
  post=$(api "posts?startDate=2099-01-01T00:00:00.000Z&endDate=2099-01-31T00:00:00.000Z" | jq -re '.p[0].i') || { echo "the scheduled post is gone" >&2; exit 1; }
  image=$(api "posts/$post" | jq -re '.posts[0] | select(.state == "QUEUE" and (.content | contains("Kept post"))) | .image[0].path') || { echo "its text is gone" >&2; exit 1; }
  type=$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$url/uploads/${image#*/uploads/}")
  [ "$type" = image/png ] || { echo "its picture is gone: $type" >&2; exit 1; }
  docker exec "$3-postiz-temporal-1" temporal workflow list --address postiz-temporal:7233 --query 'ExecutionStatus="Running"' --output json | jq -e --arg post "$post" 'any(.[]; tostring | contains($post))' >/dev/null ||
    { echo "nothing will send the post: $(docker exec "$3-postiz-temporal-1" temporal workflow list --address postiz-temporal:7233 --output json | jq -c '[.[].execution.workflowId]')" >&2; exit 1; }
  ;;
esac
