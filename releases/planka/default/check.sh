#!/bin/sh
# A project, a board and a card with an attached file, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-planka-1" printenv DEFAULT_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
answer=$(curl -sS -m 30 -H "Content-Type: application/json" "$url/api/access-tokens" --data "{\"emailOrUsername\": \"admin\", \"password\": \"$password\"}")
pending=$(echo "$answer" | jq -r '.pendingToken // empty')
if [ -n "$pending" ]; then
  signature=$(api terms | jq -re .item.signature)
  answer=$(api access-tokens/accept-terms --data "{\"pendingToken\": \"$pending\", \"signature\": \"$signature\"}")
fi
token=$(echo "$answer" | jq -re .item) || { echo "cannot log in: $answer" >&2; exit 1; }
case $1 in
seed)
  project=$(api projects --data '{"type": "private", "name": "Kept project"}' | jq -re .item.id)
  board=$(api "projects/$project/boards" --data '{"position": 65536, "name": "Kept board"}' | jq -re .item.id)
  list=$(api "boards/$board/lists" --data '{"type": "active", "position": 65536, "name": "Kept list"}' | jq -re .item.id)
  card=$(api "lists/$list/cards" --data '{"type": "project", "position": 65536, "name": "Kept card", "description": "Kept text"}' | jq -re .item.id)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  curl -fsS -m 30 -o /dev/null -H "Authorization: Bearer $token" "$url/api/cards/$card/attachments" -F type=file -F name=kept.txt -F "file=@$file;type=text/plain;filename=kept.txt"
  ;;
verify)
  board=$(api projects | jq -re '.included.boards[] | select(.name == "Kept board") | .id') || { echo "the board is gone" >&2; exit 1; }
  card=$(api "boards/$board" | jq -re '.included.cards[] | select(.name == "Kept card" and .description == "Kept text") | .id') || { echo "the card is gone" >&2; exit 1; }
  file=$(api "cards/$card" | jq -re '.included.attachments[] | select(.name == "kept.txt") | .data.url') || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -b "accessToken=$token" "$url/${file#https://app.example.com/}")" = "Kept file" ] || { echo "the attached file is gone" >&2; exit 1; }
  ;;
esac
