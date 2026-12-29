#!/bin/sh
# A recipe with a picture, a file and a token another app signs in with, and a shopping list, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-mealie-1" printenv MEALIE_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
login() { api auth/token --data-urlencode "username=$1" --data-urlencode "password=$2" | jq -re .access_token; }
for known in admin changeme@example.com; do
  ! login "$known" MyPassword >/dev/null 2>&1 || { echo "the password everybody knows opens it" >&2; exit 1; }
done
token=$(login admin "$password") || { echo "cannot log in" >&2; exit 1; }
json="Content-Type: application/json"
case $1 in
seed)
  other=$(api users/api-tokens -H "$json" --data '{"name": "Kept token"}' | jq -re .token)
  recipe=$(api recipes -H "$json" --data '{"name": "Kept recipe"}' | jq -re .)
  api "recipes/$recipe" -X PATCH -H "$json" --data "{\"description\": \"$other\"}" >/dev/null
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    api "recipes/$recipe/image" -X PUT -F "image=@-;filename=kept.png;type=image/png" -F extension=png >/dev/null
  printf 'Kept file' | api "recipes/$recipe/assets" -F name=kept -F icon=mdi-file -F extension=txt -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  api households/shopping/lists -H "$json" --data '{"name": "Kept list"}' >/dev/null
  ;;
verify)
  recipe=$(api recipes/kept-recipe) || { echo "the recipe is gone" >&2; exit 1; }
  id=$(echo "$recipe" | jq -re .id)
  file=$(echo "$recipe" | jq -re '.assets[0].fileName') || { echo "the recipe lost its file" >&2; exit 1; }
  [ "$(api "media/recipes/$id/assets/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  api "media/recipes/$id/images/original.webp" -o /dev/null || { echo "its picture is gone" >&2; exit 1; }
  api households/shopping/lists | jq -e 'any(.items[]; .name == "Kept list")' >/dev/null || { echo "the shopping list is gone" >&2; exit 1; }
  token=$(echo "$recipe" | jq -re .description)
  api users/self | jq -e '.username == "admin"' >/dev/null || { echo "the token does not open it any more" >&2; exit 1; }
  ;;
esac
