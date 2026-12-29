#!/bin/sh
# An account, a website with a visit it counted, a goal and the API key that reads them, through the app's own API.
set -eu
# The API is a second service on the same domain.
url=http://$(docker inspect "$3-backend-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):3001/api
agent="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
api() {
  path=$1
  shift
  curl -fsS -m 30 -A "$agent" -H "Origin: https://app.example.com" -H "Cookie: ${cookie:-}" ${key:+-H "Authorization: Bearer $key"} -H "Content-Type: application/json" "$url/$path" "$@"
}
login() {
  cookie=$(api "auth/$1/email" -o /dev/null -D - --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | sed -n 's/^set-cookie: \([^;]*\).*/\1/Ip' | paste -s -d ';')
  [ -n "$cookie" ] || { echo "cannot log in" >&2; exit 1; }
}
views() { api "sites/$site/overview?start_date=$(date -u -d "2 days ago" +%F)&end_date=$(date -u -d tomorrow +%F)&time_zone=UTC" | jq -e '(.data.pageviews | tonumber) == 1' >/dev/null; }
case $1 in
seed)
  login sign-up
  organization=$(api auth/organization/create --data '{"name": "Kept organization", "slug": "kept"}' | jq -re .id)
  site=$(api "organizations/$organization/sites" --data '{"domain": "kept.example.com", "name": "Kept site", "blockBots": false}' | jq -re '.siteId // .id')
  # Only this answer shows the key: the goal keeps it.
  secret=$(api auth/api-key/create --data '{"name": "kept"}' | jq -re .key)
  api "sites/$site/goals" --data "{\"name\": \"$secret\", \"goalType\": \"path\", \"config\": {\"pathPattern\": \"/kept\"}}" >/dev/null
  api track -H "X-Forwarded-For: 81.2.69.142" --data "{\"type\": \"pageview\", \"site_id\": \"$site\", \"hostname\": \"kept.example.com\", \"pathname\": \"/kept\", \"querystring\": \"\",
    \"screenWidth\": 1920, \"screenHeight\": 1080, \"language\": \"en\", \"page_title\": \"Kept\", \"referrer\": \"\"}" >/dev/null
  for _ in $(seq 30); do
    views 2>/dev/null && exit
    sleep 1
  done
  echo "the visit was not counted" >&2
  exit 1
  ;;
verify)
  login sign-in
  organization=$(api auth/organization/list | jq -re '.[] | select(.name == "Kept organization") | .id') || { echo "the organization is gone" >&2; exit 1; }
  site=$(api "organizations/$organization/sites" | jq -re '.sites[] | select(.name == "Kept site") | .siteId // .id') || { echo "the website is gone" >&2; exit 1; }
  key=$(api "sites/$site/goals" | jq -re '.data[0] | select(.config.pathPattern == "/kept") | .name') || { echo "the goal is gone" >&2; exit 1; }
  cookie=
  views || { echo "its visit is gone, or the API key" >&2; exit 1; }
  ;;
esac
