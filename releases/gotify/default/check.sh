#!/bin/sh
# An application and a message sent with its token, through the app's own API.
set -eu
password=$(docker exec "$3-gotify-1" printenv GOTIFY_DEFAULTUSER_PASS)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  token=$(api application --data '{"name": "Kept app"}' | jq -re .token)
  curl -fsS -m 30 -H "X-Gotify-Key: $token" -F "title=Kept title" -F "message=Kept text" "$url/message" >/dev/null
  ;;
verify)
  app=$(api application | jq -e '.[] | select(.name == "Kept app") | .id') || { echo "the application is gone" >&2; exit 1; }
  api "application/$app/message" | jq -e '.messages[] | select(.title == "Kept title" and .message == "Kept text")' >/dev/null ||
    { echo "the message is gone" >&2; exit 1; }
  ;;
esac
