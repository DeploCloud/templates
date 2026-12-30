#!/bin/sh
# An account, a collection with a tagged link and its uploaded PDF, and an access token, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(json session --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .response.token) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  json users --data '{"name": "Keeper", "username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  collection=$(json collections --data '{"name": "Kept collection"}' | jq -re .response.id)
  # The token, as another app would hold it, is the link's own text.
  other=$(json tokens --data '{"name": "Kept token", "expires": 4}' | jq -re .response.secretKey)
  link=$(json links --data "{\"type\": \"pdf\", \"name\": \"Kept link\", \"description\": \"$other\", \"collection\": {\"id\": $collection}, \"tags\": [{\"name\": \"kept\"}]}" | jq -re .response.id)
  printf 'Kept file' | api "archives/$link?format=2" -F "file=@-;filename=kept.pdf;type=application/pdf" >/dev/null
  ;;
verify)
  image=$(docker inspect -f '{{.Config.Image}}' "$3-linkwarden-1")
  runs=$(docker exec "$3-linkwarden-1" node -p 'require("/data/apps/web/package.json").version')
  case $image in *":$runs@"*) ;; *) echo "it runs $runs, not the version of its image" >&2; exit 1 ;; esac
  login
  api collections | jq -e 'any(.response[]; .name == "Kept collection")' >/dev/null || { echo "the collection is gone" >&2; exit 1; }
  link=$(api links | jq -ce '.response[] | select(.name == "Kept link" and any(.tags[]; .name == "kept"))') || { echo "the link is gone" >&2; exit 1; }
  token=$(echo "$link" | jq -re .description)
  api collections >/dev/null || { echo "the access token does not work any more" >&2; exit 1; }
  [ "$(api "archives/$(echo "$link" | jq -re .id)?format=2")" = "Kept file" ] || { echo "its PDF is gone" >&2; exit 1; }
  ;;
esac
