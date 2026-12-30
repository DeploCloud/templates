#!/bin/sh
# An account and an item with an attached file and an API key in its description, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: ${token:-}" "$url/api/v1/$path" "$@"
}
json="Content-Type: application/json"
login() {
  token=$(api users/login -H "$json" --data '{"username": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api users/register -H "$json" --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  login
  key=$(api users/self/api-keys -H "$json" --data '{"name": "Kept key"}' | jq -re .token)
  type=$(api entity-types | jq -re '[.[] | select(.isLocation == false)][0].id')
  item=$(api entities -H "$json" --data "{\"name\": \"Kept item\", \"description\": \"$key\", \"quantity\": 3, \"entityTypeId\": \"$type\"}" | jq -re .id)
  printf 'Kept file' | api "entities/$item/attachments" -F "file=@-;filename=kept.txt;type=text/plain" -F name=kept.txt -F type=attachment >/dev/null
  ;;
verify)
  login
  item=$(api "entities?q=Kept" | jq -re '.items[] | select(.name == "Kept item" and .quantity == 3) | .id') || { echo "the item is gone" >&2; exit 1; }
  file=$(api "entities/$item" | jq -re '.attachments[0].id') || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(api "entities/$item/attachments/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  token="Bearer $(api "entities/$item" | jq -re .description)"
  api users/self | jq -e '.item.email == "keeper@example.com"' >/dev/null || { echo "its API key does not work any more" >&2; exit 1; }
  ;;
esac
