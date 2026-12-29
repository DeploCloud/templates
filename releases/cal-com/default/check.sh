#!/bin/sh
# An account with its hours, an event type and a guest's booking, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36" "$url/api/$path" "$@"
}
post() {
  api "$1" -H "Content-Type: application/json" --data "$2"
}
login() {
  csrf=$(api auth/csrf | jq -re .csrfToken)
  api auth/callback/credentials -o /dev/null --data-urlencode "csrfToken=$csrf" --data-urlencode email=keeper@example.com --data-urlencode password=Kept-by-Deplo-2026 -d json=true || true
  api auth/session | jq -e '.user.email == "keeper@example.com"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  post auth/setup '{"username": "keeper", "full_name": "Keeper", "email_address": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  post "trpc/availability/schedule.create?batch=1" '{"0": {"json": {"name": "Kept hours"}}}' >/dev/null
  id=$(post "trpc/eventTypesHeavy/create?batch=1" '{"0": {"json": {"title": "Kept event", "slug": "kept-event", "length": 30, "locations": [{"type": "link", "link": "https://kept.example.com"}]}}}' |
    jq -re '.[0].result.data.json.eventType.id')
  slot=$(api "trpc/slots/getSchedule?batch=1" -G --data-urlencode "input={\"0\": {\"json\": {\"eventTypeId\": $id, \"startTime\": \"$(date -u -d '+2 days' +%FT00:00:00.000Z)\", \"endTime\": \"$(date -u -d '+12 days' +%FT00:00:00.000Z)\", \"timeZone\": \"UTC\"}}}" |
    jq -re '[.[0].result.data.json.slots[][]][0].time')
  post book/event "{\"eventTypeId\": $id, \"eventTypeSlug\": \"kept-event\", \"user\": \"keeper\", \"start\": \"$slot\", \"end\": \"$(date -u -d "$slot +30 minutes" +%FT%T.000Z)\", \"timeZone\": \"UTC\", \"language\": \"en\", \"metadata\": {},
    \"responses\": {\"name\": \"Kept guest\", \"email\": \"guest@example.com\", \"location\": {\"value\": \"link\", \"optionValue\": \"\"}, \"notes\": \"Kept notes\"}}" >/dev/null
  ;;
verify)
  login
  api "trpc/availability/list?batch=1" -G --data-urlencode 'input={"0": {"json": null}}' | jq -e 'any(.. | objects; .name? == "Kept hours")' >/dev/null || { echo "the hours are gone" >&2; exit 1; }
  api "trpc/bookings/get?batch=1" -G --data-urlencode 'input={"0": {"json": {"limit": 10, "filters": {"statuses": ["upcoming"]}}}}' |
    jq -e '.[0].result.data.json.bookings[] | select(.eventType.slug == "kept-event" and .attendees[0].email == "guest@example.com" and .description == "Kept notes")' >/dev/null || { echo "the booking is gone" >&2; exit 1; }
  ;;
esac
