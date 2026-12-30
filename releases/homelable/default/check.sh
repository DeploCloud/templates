#!/bin/sh
# A machine on the diagram, a page of documentation and a picture, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
echo "$png" | base64 -d >"$work/kept.png"
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
password=$(docker exec "$3-homelable-backend-1" printenv ADMIN_PASSWORD)
token=$(json auth/login --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  json nodes --data '{"type": "server", "label": "Kept server", "ip": "192.0.2.10", "notes": "Kept text"}' >/dev/null
  picture=$(api media/upload -F "file=@$work/kept.png;type=image/png" | jq -re .url)
  json documents --data "{\"title\": \"Kept page\", \"body\": \"Kept text ![kept]($picture)\"}" >/dev/null
  ;;
verify)
  json nodes | jq -e '.[] | select(.label == "Kept server" and .ip == "192.0.2.10")' >/dev/null || { echo "the machine is gone" >&2; exit 1; }
  id=$(json documents | jq -re '.[] | select(.title == "Kept page") | .id') || { echo "the page is gone" >&2; exit 1; }
  picture=$(json "documents/$id" | jq -re .body | sed -n 's/.*Kept text !\[kept\](\/api\/v1\/\([^)]*\)).*/\1/p')
  [ -n "$picture" ] || { echo "the page lost its text" >&2; exit 1; }
  api "$picture" | cmp -s - "$work/kept.png" || { echo "the picture is gone" >&2; exit 1; }
  ;;
esac
