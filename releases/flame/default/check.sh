#!/bin/sh
# An app with an uploaded icon and a bookmark that holds a sign-in token, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-flame-1" printenv PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization-Flame: Bearer ${token:-}" "$url/api/$path" "$@"
}
icon='<svg xmlns="http://www.w3.org/2000/svg"><title>Kept icon</title></svg>'
json="Content-Type: application/json"
token=$(api auth -H "$json" --data "{\"password\": \"$password\", \"duration\": \"14d\"}" | jq -re .data.token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  printf '%s' "$icon" | api apps -F "icon=@-;filename=kept.svg;type=image/svg+xml" -F "name=Kept app" -F url=https://kept.example.com -F "description=Kept text" -F isPublic=0 >/dev/null
  category=$(api categories -H "$json" --data '{"name": "Kept category", "isPublic": false}' | jq -re .data.id)
  api bookmarks -H "$json" --data "{\"name\": \"Kept bookmark\", \"url\": \"https://kept.example.com/#$token\", \"categoryId\": $category, \"icon\": \"\", \"isPublic\": false}" >/dev/null
  ;;
verify)
  file=$(api apps | jq -re '.data[] | select(.name == "Kept app" and .description == "Kept text") | .icon') || { echo "the app is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/uploads/$file")" = "$icon" ] || { echo "its icon is gone" >&2; exit 1; }
  link=$(api categories | jq -re '.data[] | select(.name == "Kept category") | .bookmarks[] | select(.name == "Kept bookmark") | .url') || { echo "the bookmark is gone" >&2; exit 1; }
  api auth/validate -H "$json" --data "{\"token\": \"${link#*#}\"}" >/dev/null || { echo "who was signed in is signed out: the app has another secret" >&2; exit 1; }
  ;;
esac
