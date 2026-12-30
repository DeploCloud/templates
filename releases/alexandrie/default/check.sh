#!/bin/sh
# A user, a document found again by the search, and an uploaded picture served from the storage.
set -eu
address() { docker inspect "$1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'; }
api=http://$(address "$3-alexandrie-api-1"):8201/api
files=http://$(address "$3-alexandrie-s3-1"):9000/alexandrie
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
call() {
  path=$1
  shift
  curl -sS --fail-with-body -m 30 -H "Cookie: $(cat "$work/cookies")" "$api/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
json="Content-Type: application/json"
: >"$work/cookies"
if [ "$1" = seed ]; then
  call users -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "email": "keeper@example.com"}' >/dev/null
fi
user=$(call auth -D "$work/headers" -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .result.id) || { echo "cannot log in" >&2; exit 1; }
tr -d '\r' <"$work/headers" | sed -n 's/^set-cookie: \([^;]*\);.*/\1/Ip' | paste -sd ';' >"$work/cookies"
case $1 in
seed)
  document=$(call nodes -H "$json" --data '{"name": "Kept document", "role": 3, "accessibility": 1, "content": "Kept text", "content_compiled": "<p>Kept text</p>"}' | jq -re .result.id)
  echo "$png" | base64 -d >"$work/kept.png"
  call resources -F "file=@$work/kept.png;type=image/png" -F "parent_id=$document" >/dev/null
  ;;
verify)
  nodes=$(call "nodes/user/$user")
  document=$(echo "$nodes" | jq -re '.result[] | select(.name == "Kept document") | .id') || { echo "the document is gone: $nodes" >&2; exit 1; }
  call "nodes/$document" | grep -q "Kept text" || { echo "its text is gone" >&2; exit 1; }
  file=$(echo "$nodes" | jq -re '.result[] | select(.name == "kept.png") | .id') || { echo "the picture is gone: $nodes" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$files/$user/$file.png" | base64 -w 0)" = "$png" ] || { echo "the picture's file is gone" >&2; exit 1; }
  ;;
esac
