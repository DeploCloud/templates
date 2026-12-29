#!/bin/sh
# An account and its board with a card, a comment and an attached file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Authorization: Bearer ${token:-}" -H "X-User-Id: ${user:-}" -H "X-Auth-Token: ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
account() {
  user=$(echo "$1" | jq -re .id)
  token=$(echo "$1" | jq -re .token)
}
case $1 in
seed)
  answer=$(json users/register --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}') || { echo "cannot sign up: $answer" >&2; exit 1; }
  account "$answer"
  answer=$(json api/boards --data '{"title": "Kept board", "permission": "private"}')
  board=$(echo "$answer" | jq -re ._id)
  lane=$(echo "$answer" | jq -re .defaultSwimlaneId)
  list=$(json "api/boards/$board/lists" --data '{"title": "Kept list"}' | jq -re ._id)
  card=$(json "api/boards/$board/lists/$list/cards" --data "{\"title\": \"Kept card\", \"description\": \"Kept text\", \"authorId\": \"$user\", \"swimlaneId\": \"$lane\"}" | jq -re ._id)
  json "api/boards/$board/cards/$card/comments" --data "{\"authorId\": \"$user\", \"comment\": \"Kept comment\"}" >/dev/null
  json api/attachment/upload --data "{\"boardId\": \"$board\", \"swimlaneId\": \"$lane\", \"listId\": \"$list\", \"cardId\": \"$card\",
    \"fileName\": \"kept.txt\", \"fileType\": \"text/plain\", \"fileData\": \"$(printf 'Kept file' | base64)\"}" | jq -e .success >/dev/null
  ;;
verify)
  answer=$(json users/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  account "$answer"
  board=$(json "api/users/$user/boards" | jq -re '.[] | select(.title == "Kept board") | ._id') || { echo "the board is gone" >&2; exit 1; }
  list=$(json "api/boards/$board/lists" | jq -re '.[] | select(.title == "Kept list") | ._id') || { echo "the list is gone" >&2; exit 1; }
  card=$(json "api/boards/$board/lists/$list/cards" | jq -re '.[] | select(.title == "Kept card" and .description == "Kept text") | ._id') || { echo "the card is gone" >&2; exit 1; }
  json "api/boards/$board/cards/$card/comments" | jq -e 'any(.[]; .comment == "Kept comment")' >/dev/null || { echo "the comment is gone" >&2; exit 1; }
  file=$(json "api/attachment/list/$board" | jq -re --arg card "$card" '.attachments[] | select(.fileName == "kept.txt" and .cardId == $card) | .attachmentId') || { echo "the attachment is gone" >&2; exit 1; }
  [ "$(json "api/attachment/download/$file" | jq -r .base64Data | base64 -d)" = "Kept file" ] || { echo "the attached file is gone" >&2; exit 1; }
  ;;
esac
