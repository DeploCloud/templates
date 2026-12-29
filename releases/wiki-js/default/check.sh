#!/bin/sh
# A page and an uploaded file, written by the admin the app starts with, through the app's own API.
set -eu
url=$2
email=$(docker exec "$3-wiki-js-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-wiki-js-1" printenv ADMIN_PASS)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
json="Content-Type: application/json"
api() {
  path=$1
  shift
  answer=$(curl --fail-with-body -sS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/_api/$path" "$@") ||
    { echo "$path: $answer" >&2; return 1; }
  printf '%s' "$answer"
}
site=sites/$(api "bootstrap?hostname=app.example.com" | jq -re .site.id)
strategy=$(api "$site/auth/strategies" | jq -re '.[0].id')
login=$(api "$site/auth/login" -X PUT -H "$json" --data "{\"strategyId\": \"$strategy\", \"username\": \"$email\", \"password\": \"$password\"}")
echo "$login" | jq -e .authenticated >/dev/null || { echo "cannot log in: $login" >&2; exit 1; }
case $1 in
seed)
  file=$(printf 'Kept file' | api "$site/assets?fileName=kept.csv" -H "Content-Type: text/csv" --data-binary @- | jq -re .asset.id)
  api "$site/pages" -H "$json" --data "{\"path\": \"kept\", \"title\": \"Kept page\", \"description\": \"$file\", \"editor\": \"markdown\", \"content\": \"Kept text\", \"render\": \"<p>Kept text</p>\", \"publishState\": \"published\"}" >/dev/null
  ;;
verify)
  id=$(api "$site/pages/search?query=kept" | jq -re 'first(.. | objects | select(.title? == "Kept page")) | .id') || { echo "the page is gone" >&2; exit 1; }
  page=$(api "$site/pages/$id?withContent=true")
  echo "$page" | jq -e '.content == "Kept text"' >/dev/null || { echo "the page lost its text: $page" >&2; exit 1; }
  [ "$(api "$site/assets/$(echo "$page" | jq -r .description)/content")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
