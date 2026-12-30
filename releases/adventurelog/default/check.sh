#!/bin/sh
# A place with a photo and a file, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-adventurelog-1" printenv DJANGO_ADMIN_PASSWORD)
call() {
  path=$1
  shift
  curl -fsS -m 60 -H "Origin: https://app.example.com" -H "X-Session-Token: ${session:-}" "$url$path" "$@"
}
session=$(jq -n --arg password "$password" '{username: "admin", $password}' | call /api/auth/app/v1/auth/login -H "Content-Type: application/json" --data @- | jq -re .meta.session_token) ||
  { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  place=$(call /api/locations -H "Content-Type: application/json" --data '{"name": "Kept place", "description": "Kept words", "latitude": 41.890251, "longitude": 12.492373}' | jq -re .id)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$file"
  call /api/images -F "content_type=location" -F "object_id=$place" -F "image=@$file;filename=kept.png;type=image/png" >/dev/null
  echo "Kept file" >"$file"
  call /api/attachments -F "content_type=location" -F "object_id=$place" -F "name=Kept file" -F "file=@$file;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  id=$(call /api/locations | jq -re '.results[] | select(.name == "Kept place") | .id') || { echo "the place is gone" >&2; exit 1; }
  place=$(call "/api/locations/$id")
  echo "$place" | jq -e '.description == "Kept words"' >/dev/null || { echo "its words are gone" >&2; exit 1; }
  media() { echo "$place" | jq -re "$1" | sed 's|^https*://[^/]*||'; }
  case $(call "$(media '.images[0].image')" -o /dev/null -w '%{content_type}') in image/*) ;; *) echo "its photo is gone" >&2; exit 1 ;; esac
  [ "$(call "$(media '.attachments[0].file')")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
