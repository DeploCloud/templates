#!/bin/sh
# A wiki page with its history and an uploaded file, the way the editor sends them.
set -eu
url=$2
password=$(docker exec "$3-gollum-1" printenv GOLLUM_PASSWORD)
web() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" -e "$url/" "$url/$path" "$@"
}
case $1 in
seed)
  web gollum/create -o /dev/null --data-urlencode "page=Kept page" -d path=/ -d format=markdown --data-urlencode "content=Kept text" --data-urlencode "message=Kept change"
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  web gollum/upload_file -o /dev/null -F "file=@$file;filename=kept.csv"
  ;;
verify)
  [ "$(web gollum/data/Kept%20page)" = "Kept text" ] || { echo "the page is gone" >&2; exit 1; }
  web gollum/history/Kept%20page | grep -q "Kept change" || { echo "its history is gone" >&2; exit 1; }
  [ "$(web uploads/kept.csv)" = "Kept file" ] || { echo "the uploaded file is gone" >&2; exit 1; }
  ;;
esac
