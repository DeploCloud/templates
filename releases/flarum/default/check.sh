#!/bin/sh
# An account with a picture and a discussion it wrote, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Forwarded-Proto: https" ${token:+-H "Authorization: Token $token"} "$url/api/$path" "$@"
}
login() {
  token=
  token=$(api token -H "Content-Type: application/json" --data "{\"identification\": \"$1\", \"password\": \"$2\"}" | jq -re .token) || { echo "$1 cannot log in" >&2; exit 1; }
}
json="Content-Type: application/vnd.api+json"
case $1 in
seed)
  login admin "$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$3-flarum-setup-1" | sed -n 's/^ADMIN_PASSWORD=//p')"
  user=$(api users -H "$json" --data '{"data": {"type": "users", "attributes": {"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "isEmailConfirmed": true}}}' | jq -re .data.id)
  login keeper Kept-by-Deplo-2026
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$file"
  api "users/$user/avatar" -F "avatar=@$file;type=image/png;filename=kept.png" >/dev/null
  tag=$(api tags | jq -re '.data[0].id')
  api discussions -H "$json" --data "{\"data\": {\"type\": \"discussions\", \"attributes\": {\"title\": \"Kept discussion\", \"content\": \"Kept text\"},
    \"relationships\": {\"tags\": {\"data\": [{\"type\": \"tags\", \"id\": \"$tag\"}]}}}}" >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026
  posts=$(api "posts?filter%5Bauthor%5D=keeper&include=discussion,user")
  echo "$posts" | jq -e 'any(.data[]; .attributes.contentHtml // "" | contains("Kept text")) and any(.included[]; .attributes.title == "Kept discussion")' >/dev/null ||
    { echo "the discussion is gone" >&2; exit 1; }
  picture=$(echo "$posts" | jq -re '.included[] | select(.attributes.username == "keeper") | .attributes.avatarUrl | strings') || { echo "the account lost its picture" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$url/${picture#https://*/}")" = image/webp ] || { echo "its picture is gone" >&2; exit 1; }
  ;;
esac
