#!/bin/sh
# An uploaded book on a shelf, through the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-calibre-web-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/$path" "$@"
}
csrf() { web "$1" | sed -n 's/.*name="csrf_token" value="\([^"]*\)".*/\1/p' | head -n 1; }
# It takes three logins a minute.
for _ in $(seq 5); do
  code=$(web login -o /dev/null -w '%{http_code}' -d username=admin --data-urlencode "password=$password" --data-urlencode "csrf_token=$(csrf login)" || true)
  [ "$code" = 429 ] || break
  sleep 20
done
web ajax/listbooks | jq -e .rows >/dev/null 2>&1 || { echo "cannot log in: $code" >&2; exit 1; }
case $1 in
seed)
  token=$(csrf shelf/create)
  book=$(printf 'Kept text' | web upload -F "csrf_token=$token" -F "btn-upload=@-;filename=Kept book.txt;type=text/plain" | jq -re '.location | split("/") | last')
  shelf=$(web shelf/create -o /dev/null -w '%{redirect_url}' -d title="Kept shelf" --data-urlencode "csrf_token=$token")
  web "shelf/add/${shelf##*/}/$book" -H "X-Requested-With: XMLHttpRequest" -H "X-CSRFToken: $token" -X POST
  ;;
verify)
  book=$(web ajax/listbooks | jq -re '.rows[] | select(.title == "Kept book") | .id') || { echo "the book is gone" >&2; exit 1; }
  shelf=$(web "" | sed -n 's:.*href="/shelf/\([0-9]*\)".*Kept shelf.*:\1:p' | head -n 1)
  [ -n "$shelf" ] || { echo "the shelf is gone" >&2; exit 1; }
  web "shelf/$shelf" | grep -q "/book/$book\"" || { echo "the book is gone from the shelf" >&2; exit 1; }
  [ "$(web "download/$book/txt")" = "Kept text" ] || { echo "the book lost its file" >&2; exit 1; }
  ;;
esac
