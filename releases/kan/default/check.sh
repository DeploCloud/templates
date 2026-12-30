#!/bin/sh
# An account with an API key, a board and a card with its comment, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
# The page answers before the API behind it does.
for _ in $(seq 30); do
  api auth/ok >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  api auth/sign-up/email --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  key=$(api auth/api-key/create --data '{"name": "Kept key"}' | jq -re .key)
  workspace=$(api v1/workspaces --data '{"name": "Kept workspace"}' | jq -re .publicId)
  board=$(api "v1/workspaces/$workspace/boards" --data '{"name": "Kept board", "lists": ["Kept list"], "labels": ["Kept label"]}' | jq -re .publicId)
  list=$(api "v1/boards/$board" | jq -re '.lists[0].publicId')
  card=$(api v1/cards --data "{\"title\": \"Kept card\", \"description\": \"$key\", \"listPublicId\": \"$list\", \"labelPublicIds\": [], \"memberPublicIds\": [], \"position\": \"end\"}" | jq -re .publicId)
  api "v1/cards/$card/comments" --data '{"comment": "Kept comment"}' >/dev/null
  ;;
verify)
  api auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  workspace=$(api v1/workspaces | jq -re '[.. | objects | select(.name? == "Kept workspace") | .publicId][0] // empty') || { echo "the workspace is gone" >&2; exit 1; }
  board=$(api "v1/workspaces/$workspace/boards" | jq -re '[.. | objects | select(.name? == "Kept board") | .publicId][0] // empty') || { echo "the board is gone" >&2; exit 1; }
  card=$(api "v1/boards/$board" | jq -re '.lists[] | select(.name == "Kept list") | .cards[] | select(.title == "Kept card") | .publicId') || { echo "the card is gone" >&2; exit 1; }
  api "v1/cards/$card/activities" | jq -e '[.. | objects | select(.comment? == "Kept comment")] | length > 0' >/dev/null || { echo "its comment is gone: $(api "v1/cards/$card/activities")" >&2; exit 1; }
  key=$(api "v1/cards/$card" | jq -re .description)
  curl -fsS -m 30 -H "Authorization: Bearer $key" "$url/api/v1/users/me" | jq -e '.email == "keeper@example.com"' >/dev/null || { echo "the API key does not work any more" >&2; exit 1; }
  ;;
esac
