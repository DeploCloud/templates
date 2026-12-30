#!/bin/sh
# A weight entry, a photo in the gallery and a nutrition plan that names the key the app signs with, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-wger-1" printenv ADMIN_PASSWORD)
json="Content-Type: application/json"
photo=$(mktemp)
trap 'rm -f "$photo"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$photo"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Authorization: Bearer $token" "$url/api/v2/$path" "$@"
}
login() {
  curl -sS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "$json" "$url/allauth/app/v1/auth/login" --data "{\"username\": \"admin\", \"password\": \"$1\"}"
}
token=$(login "$password" | jq -re .meta.access_token) || { echo "cannot log in: $(login "$password")" >&2; exit 1; }
! login adminadmin | jq -e .meta.access_token >/dev/null 2>&1 || { echo "the well-known password works" >&2; exit 1; }
key=$(api powersync-keys | jq -cS . | sha256sum | cut -d ' ' -f 1)
case $1 in
seed)
  api weightentry/ -H "$json" --data '{"date": "2026-01-02T08:00:00Z", "weight": "71.5"}' >/dev/null
  api nutritionplan/ -H "$json" --data "{\"description\": \"Kept $key\"}" >/dev/null
  api gallery/ -F date=2026-01-02 -F "description=Kept photo" -F "image=@$photo;filename=kept.png;type=image/png" >/dev/null
  ;;
verify)
  api weightentry/ | jq -e 'any(.results[]; (.weight | tonumber) == 71.5 and (.date | startswith("2026-01-02")))' >/dev/null || { echo "the weight is gone" >&2; exit 1; }
  plan=$(api nutritionplan/ | jq -re '.results[] | select(.description | startswith("Kept ")) | .description') || { echo "the nutrition plan is gone" >&2; exit 1; }
  [ "$plan" = "Kept $key" ] || { echo "the app signs with another key" >&2; exit 1; }
  image=$(api gallery/ | jq -re '.results[] | select(.description == "Kept photo") | .image') || { echo "the photo is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Host: app.example.com" "$url/media/${image#*/media/}" | cmp -s - "$photo" || { echo "the photo lost its file: $image" >&2; exit 1; }
  ;;
esac
