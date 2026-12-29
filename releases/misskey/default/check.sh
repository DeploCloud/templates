#!/bin/sh
# The first account, its note with an attached file and a webhook with its secret, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 "$url/api/$path" -H "Content-Type: application/json" "$@"
}
login() {
  # It allows one attempt a second.
  sleep 2
  me=$(api signin-flow --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  id=$(echo "$me" | jq -re .id)
  token=$(echo "$me" | jq -re .i)
}
case $1 in
seed)
  api admin/accounts/create --data "$(jq -n --arg setup "$(docker exec "$3-misskey-1" printenv MISSKEY_SETUP_PASSWORD)" '{username: "keeper", password: "Kept-by-Deplo-2026", setupPassword: $setup}')" >/dev/null
  login
  file=$(printf 'Kept file' | curl -fsS -m 60 "$url/api/drive/files/create" -F "i=$token" -F "file=@-;type=text/plain;filename=kept.txt" | jq -re .id)
  api notes/create --data "{\"i\": \"$token\", \"text\": \"Kept note\", \"visibility\": \"followers\", \"fileIds\": [\"$file\"]}" >/dev/null
  api i/webhooks/create --data "{\"i\": \"$token\", \"name\": \"Kept webhook\", \"url\": \"https://kept.example.com/\", \"secret\": \"kept-secret\", \"on\": [\"mention\"]}" >/dev/null
  ;;
verify)
  login
  note=$(api users/notes --data "{\"i\": \"$token\", \"userId\": \"$id\"}" | jq -ce '.[] | select(.text == "Kept note" and .visibility == "followers")') || { echo "the note is gone" >&2; exit 1; }
  file=$(echo "$note" | jq -re '.files[] | select(.name == "kept.txt") | .url') || { echo "its file is not listed" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/${file#https://app.example.com/}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  api i/webhooks/list --data "{\"i\": \"$token\"}" | jq -e 'any(.[]; .name == "Kept webhook" and .secret == "kept-secret")' >/dev/null || { echo "the webhook is gone, or its secret" >&2; exit 1; }
  ;;
esac
