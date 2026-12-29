#!/bin/sh
# A topic with a picture and a reply, by the administrator, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
password=$(docker exec "$3-nodebb-1" printenv NODEBB_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "x-csrf-token: ${csrf:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
csrf=$(api api/config | jq -re .csrf_token)
json api/v3/utilities/login --data "$(jq -n --arg password "$password" '{username: "admin", password: $password}')" >/dev/null || { echo "cannot log in" >&2; exit 1; }
csrf=$(api api/config | jq -re 'select(.uid > 0) | .csrf_token') || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  picture=$(echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    api api/post/upload -F "files[]=@-;filename=kept.png;type=image/png" | jq -re .response.images[0].url)
  topic=$(json api/v3/topics --data "{\"cid\": 1, \"title\": \"Kept topic\", \"content\": \"Kept text of the topic ![kept]($picture)\", \"tags\": [\"kept\"]}" | jq -re .response.tid)
  json "api/v3/topics/$topic" --data '{"content": "Kept text of the reply"}' >/dev/null
  ;;
verify)
  topic=$(api api/recent | jq -re '.topics[] | select(.title == "Kept topic") | .tid') || { echo "the topic is gone" >&2; exit 1; }
  posts=$(api "api/topic/$topic" | jq -r '.posts[].content')
  case $posts in *"Kept text of the topic"*"Kept text of the reply"*) ;; *) echo "the topic lost its posts: $posts" >&2; exit 1 ;; esac
  picture=$(echo "$posts" | grep -o 'assets/uploads/files/[^"]*' | head -n 1) || true
  type=$(api "$picture" -o /dev/null -w '%{content_type}') || { echo "its picture is gone: $posts" >&2; exit 1; }
  [ "$type" = image/png ] || { echo "its picture is gone: $type" >&2; exit 1; }
  ;;
esac
