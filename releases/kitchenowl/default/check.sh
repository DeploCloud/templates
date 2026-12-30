#!/bin/sh
# An account and its household with a recipe, its picture and an item to buy, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  token=$(json onboarding --data '{"name": "Keeper", "username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .access_token)
  photo=$(echo "$picture" | base64 -d | api upload -F "file=@-;filename=kept.png;type=image/png" | jq -re .filename)
  household=$(json household --data '{"name": "Kept household"}' | jq -re .id)
  json "household/$household/recipe" --data "{\"name\": \"Kept recipe\", \"description\": \"Kept text\", \"photo\": \"$photo\", \"items\": [{\"name\": \"Kept spice\"}], \"tags\": [\"kept\"]}" >/dev/null
  list=$(api "household/$household/shoppinglist" | jq -re '.[0].id')
  json "shoppinglist/$list/add-item-by-name" --data '{"name": "Kept bread", "description": "two"}' >/dev/null
  ;;
verify)
  token=$(json auth --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
  household=$(api household | jq -re '.[] | select(.name == "Kept household") | .id') || { echo "the household is gone" >&2; exit 1; }
  recipe=$(api "household/$household/recipe" | jq -re '.[] | select(.name == "Kept recipe" and .description == "Kept text") | .id') || { echo "the recipe is gone" >&2; exit 1; }
  photo=$(api "recipe/$recipe" | jq -re 'select(any(.items[]; .name == "Kept spice")) | .photo') || { echo "its ingredient or its picture is gone" >&2; exit 1; }
  [ "$(api "upload/$photo" | base64 -w 0)" = "$picture" ] || { echo "its picture is gone" >&2; exit 1; }
  api "household/$household/shoppinglist" | jq -e 'any(.[].items[]; .name == "Kept bread" and .description == "two")' >/dev/null || { echo "the item to buy is gone" >&2; exit 1; }
  ;;
esac
