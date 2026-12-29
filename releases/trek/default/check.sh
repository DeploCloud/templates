#!/bin/sh
# A trip with a packing item and an uploaded file, and a stored key, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-trek-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
token=$(jq -n --arg password "$password" '{email: "admin@trek.local", $password}' | json auth/login --data @- | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  trip=$(json trips --data '{"title": "Kept trip", "description": "Kept text", "start_date": "2027-05-01", "end_date": "2027-05-03"}' | jq -re .trip.id)
  json "trips/$trip/packing" --data '{"name": "Kept hat", "category": "Clothes", "quantity": 2}' >/dev/null
  printf 'Kept file' | api "trips/$trip/files" -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  json settings -X PUT --data '{"key": "carto_api_key", "value": "kept-secret"}' >/dev/null
  ;;
verify)
  trip=$(api trips | jq -re '.trips[] | select(.title == "Kept trip" and .description == "Kept text") | .id') || { echo "the trip is gone" >&2; exit 1; }
  api "trips/$trip/packing" | jq -e 'any(.items[]; .name == "Kept hat" and .quantity == 2)' >/dev/null || { echo "the packing item is gone" >&2; exit 1; }
  file=$(api "trips/$trip/files" | jq -re '.files[] | select(.original_name == "kept.txt") | .id') || { echo "the file is gone from the trip" >&2; exit 1; }
  [ "$(api "trips/$trip/files/$file/download")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  api settings | jq -e '.settings.carto_api_key == "kept-secret"' >/dev/null || { echo "the stored key is gone" >&2; exit 1; }
  ;;
esac
