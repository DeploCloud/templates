#!/bin/sh
# An account and an album with an uploaded photo, through the app's own API.
set -eu
url=$2
photo=$(mktemp)
trap 'rm -f "$photo"' EXIT
# One white pixel.
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg== | base64 -d >"$photo"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json="Content-Type: application/json"
login() {
  token=$(api auth/login -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .accessToken) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api auth/admin-sign-up -H "$json" --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  id=$(api assets -F "assetData=@$photo;type=image/png;filename=kept.png" -F fileCreatedAt=2026-01-02T03:04:05.000Z -F fileModifiedAt=2026-01-02T03:04:05.000Z | jq -re .id)
  api albums -H "$json" --data "{\"albumName\": \"Kept album\", \"description\": \"Kept text\", \"assetIds\": [\"$id\"]}" >/dev/null
  ;;
verify)
  login
  album=$(api albums | jq -re '.[] | select(.albumName == "Kept album" and .description == "Kept text") | .id') || { echo "the album is gone" >&2; exit 1; }
  id=$(api search/metadata -H "$json" --data "{\"albumIds\": [\"$album\"]}" | jq -re '.assets.items[] | select(.originalFileName == "kept.png") | .id') ||
    { echo "the album lost its photo" >&2; exit 1; }
  api "assets/$id/original" | cmp -s - "$photo" || { echo "the photo's file is gone" >&2; exit 1; }
  ;;
esac
