#!/bin/sh
# An account and its organizer with an event, its cover picture, a ticket whose name holds the picture's checksum and
# somebody who has one, through the app's own API.
set -eu
url=$2
picture=$(mktemp)
trap 'rm -f "$picture"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Accept: application/json" -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() { token=$(json auth/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }; }
image() { api "events/$event/images" | jq -re '.data[] | select(.type == "EVENT_COVER") | .url' | sed 's|^https://[^/]*||'; }
sum() { curl -fsS -m 30 "$url$(image)" | sha256sum | cut -c 1-64; }
case $1 in
seed)
  python3 -c 'import struct, sys, zlib
chunk = lambda name, data: struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1200, 600, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + b"\x80" * 1200) * 600)) + chunk(b"IEND", b""))' "$picture"
  json auth/register --data '{"first_name": "Keeper", "last_name": "Kept", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "password_confirmation": "Kept-by-Deplo-2026", "timezone": "UTC", "currency_code": "EUR", "locale": "en"}' >/dev/null
  login
  organizer=$(json organizers --data '{"name": "Kept organizer", "email": "keeper@example.com", "timezone": "UTC", "currency": "EUR"}' | jq -re .data.id)
  event=$(json events --data "{\"title\": \"Kept event\", \"description\": \"Kept text\", \"organizer_id\": $organizer, \"timezone\": \"UTC\", \"currency\": \"EUR\", \"start_date\": \"2099-01-05T10:00:00\", \"end_date\": \"2099-01-05T12:00:00\"}" | jq -re .data.id)
  api "events/$event/images" -F "image=@$picture;filename=kept.png;type=image/png" -F type=EVENT_COVER >/dev/null
  category=$(api "events/$event/product-categories" | jq -re '.data[0].id')
  json "events/$event/products" --data "{\"title\": \"Kept ticket $(sum)\", \"type\": \"PAID\", \"product_type\": \"TICKET\", \"product_category_id\": $category, \"prices\": [{\"price\": 7}]}" >/dev/null
  product=$(api "events/$event/products" | jq -ce '.data[0] | {product_id: .id, product_price_id: .prices[0].id}')
  json "events/$event/attendees" --data "$(echo "$product" | jq -c '. + {email: "guest@example.com", first_name: "Kept", last_name: "Guest", amount_paid: 7, send_confirmation_email: false, locale: "en"}')" >/dev/null
  ;;
verify)
  login
  event=$(api events | jq -re '.data[] | select(.title == "Kept event") | .id') || { echo "the event is gone" >&2; exit 1; }
  sum=$(sum)
  api "events/$event/products" | jq -e --arg title "Kept ticket $sum" 'any(.data[]; .title == $title)' >/dev/null || { echo "the ticket is gone, or the event's picture is not the same" >&2; exit 1; }
  api "events/$event/attendees" | jq -e 'any(.data[]; .email == "guest@example.com" and .last_name == "Guest")' >/dev/null || { echo "the attendee is gone" >&2; exit 1; }
  ;;
esac
