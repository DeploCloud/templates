#!/bin/sh
# The first account, then a board with a card, its picture and a comment, through the app's own API.
set -eu
if [ "$1" = inputs ]; then
  printf 'SMTP_ADDRESS=smtp.example.com\nSMTP_USERNAME=keeper@example.com\nSMTP_PASSWORD=dummy\n'
  exit
fi
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
echo "$png" | base64 -d >"$work/kept.png"
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Accept: application/json" "$url$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
json /session --data '{"email_address": "keeper@example.com"}' >/dev/null
# The code goes out by email, and here there is no mail account to send it from.
code=$(docker exec "$3-fizzy-1" bin/rails runner 'puts "code " + MagicLink.order(:created_at).last.code' | sed -n 's/^code //p')
json /session/magic_link --data "{\"code\": \"$code\"}" | jq -e .session_token >/dev/null || { echo "cannot log in" >&2; exit 1; }
[ "$1" = verify ] || json /signup/completion --data '{"signup": {"full_name": "Keeper"}}' >/dev/null
slug=$(json /my/identity | jq -re '.accounts[0].slug') || { echo "the account is gone" >&2; exit 1; }
case $1 in
seed)
  json "$slug/boards" --data '{"board": {"name": "Kept board"}}'
  board=$(json "$slug/boards" | jq -re '.[] | select(.name == "Kept board") | .id')
  api "$slug/boards/$board/cards" -F "card[title]=Kept card" -F "card[description]=Kept text" -F "card[image]=@$work/kept.png;type=image/png"
  card=$(json "$slug/cards?board_ids[]=$board" -g | jq -re '.[] | select(.title == "Kept card") | .number')
  json "$slug/cards/$card/comments" --data '{"comment": {"body": "Kept comment"}}'
  ;;
verify)
  board=$(json "$slug/boards" | jq -re '.[] | select(.name == "Kept board") | .id') || { echo "the board is gone" >&2; exit 1; }
  card=$(json "$slug/cards?board_ids[]=$board" -g | jq -ce '.[] | select(.title == "Kept card" and (.description | contains("Kept text")))') || { echo "the card is gone" >&2; exit 1; }
  json "$slug/cards/$(printf %s "$card" | jq -re .number)/comments" | grep -q "Kept comment" || { echo "the comment is gone" >&2; exit 1; }
  # The picture's address leads to the file on the public https address: only its path works here.
  file=$(api "/$(printf %s "$card" | jq -re .image_url | sed 's|^https*://[^/]*||; s|^/||')" -o /dev/null -w '%{redirect_url}')
  api "/${file#*://*/}" -o "$work/image" || true
  cmp -s "$work/image" "$work/kept.png" || { echo "the picture is gone: $file $card" >&2; exit 1; }
  ;;
esac
