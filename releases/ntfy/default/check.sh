#!/bin/sh
# An account with an access token and a subscription, and a message with a file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "$user" "$url/$path" "$@"
}
keeper=keeper:Kept-by-Deplo-2026
case $1 in
seed)
  user=admin:$(docker exec "$3-ntfy-1" printenv NTFY_ADMIN_PASSWORD)
  api v1/users --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  api v1/users/access --data '{"username": "keeper", "topic": "kept", "permission": "read-write"}' >/dev/null
  user=$keeper
  api v1/account/token --data '{"label": "Kept token"}' >/dev/null
  api v1/account/subscription --data '{"base_url": "https://app.example.com", "topic": "kept", "display_name": "Kept topic"}' >/dev/null
  api kept -X PUT -H "Title: Kept title" -H "Message: Kept message" -H "Filename: kept.txt" --data-binary "Kept file" >/dev/null
  ;;
verify)
  user=$keeper
  account=$(api v1/account) || { echo "cannot log in" >&2; exit 1; }
  echo "$account" | jq -e 'any(.subscriptions[]?; .topic == "kept" and .display_name == "Kept topic")' >/dev/null || { echo "the subscription is gone" >&2; exit 1; }
  token=$(echo "$account" | jq -re '.tokens[]? | select(.label == "Kept token") | .token') || { echo "the token is gone" >&2; exit 1; }
  # An access token signs in without a name.
  user=:$token
  file=$(api "kept/json?poll=1&since=all" | jq -re 'select(.title == "Kept title" and .message == "Kept message") | .attachment.url') || { echo "the message is gone" >&2; exit 1; }
  [ "$(api "file/${file##*/}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
