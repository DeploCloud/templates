#!/bin/sh
# A website and a visit it counted, through the app's own API.
set -eu
password=$(docker exec "$3-umami-1" printenv ADMIN_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36" \
    -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
# The generated password is set right after the first start.
for _ in 1 2 3 4 5 6 7 8 9 10; do
  token=$(api auth/login --data "{\"username\": \"admin\", \"password\": \"$password\"}" 2>/dev/null | jq -re .token) && break
  sleep 2
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  id=$(api websites --data '{"name": "Kept site", "domain": "kept.example.com"}' | jq -re .id)
  api send --data "{\"type\": \"event\", \"payload\": {
    \"website\": \"$id\", \"hostname\": \"kept.example.com\", \"url\": \"/kept\", \"title\": \"Kept\", \"language\": \"en\", \"screen\": \"1920x1080\", \"referrer\": \"\"
  }}" >/dev/null
  ;;
verify)
  id=$(api websites | jq -re '.data[] | select(.name == "Kept site") | .id') || { echo "the website is gone" >&2; exit 1; }
  stats=$(api "websites/$id/stats?startAt=0&endAt=$(($(date +%s) + 60))000")
  echo "$stats" | jq -e '(.pageviews.value? // .pageviews) == 1' >/dev/null || { echo "its visit is gone: $stats" >&2; exit 1; }
  ;;
esac
