#!/bin/sh
# A document with an attached file, written by the user the sign-in page lets in.
set -eu
url=$2
email=$(docker exec "$3-dex-1" printenv OUTLINE_ADMIN_EMAIL)
password=$(docker exec "$3-dex-1" printenv OUTLINE_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# The sign-in page is a second service: like the domain, this sends /dex to it and the rest to the app.
dex=http://$(docker inspect "$3-dex-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):5556
web() {
  path=${1#https://app.example.com}
  shift
  case $path in /dex*) to=$dex ;; *) to=$url ;; esac
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" "$to$path" "$@"
}
next() { web "$@" -o /dev/null -w '%{redirect_url}' | sed 's|^http://[^/]*|https://app.example.com|'; }
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "Authorization: Bearer $token" "$url$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
touch "$work/jar"
page=$(next /auth/oidc)
page=$(next "$page")
case $page in */local/login*) ;; *) page=$(next "$page") ;; esac
back=$(next "$page" --data-urlencode "login=$email" --data-urlencode "password=$password")
case $back in *code=*) ;; *) back=$(next "$back") ;; esac
next "$back" >"$work/home"
token=$(awk '$6 == "accessToken" {print $7}' "$work/jar")
[ -n "$token" ] || { echo "cannot log in: $page, $back, $(cat "$work/home")" >&2; exit 1; }
case $1 in
seed)
  collection=$(json /api/collections.create --data '{"name": "Kept collection"}' | jq -re .data.id)
  document=$(json /api/documents.create --data "{\"collectionId\": \"$collection\", \"title\": \"Kept document\", \"text\": \"Kept text\", \"publish\": true}" | jq -re .data.id)
  json /api/attachments.create --data "{\"name\": \"kept.txt\", \"documentId\": \"$document\", \"contentType\": \"text/plain\", \"size\": 9}" >"$work/upload"
  printf 'Kept file' >"$work/kept.txt"
  api /api/files.create -F "key=$(jq -re .data.form.key "$work/upload")" -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  json /api/documents.update --data "{\"id\": \"$document\", \"text\": \"Kept text\\n\\n[kept.txt 9]($(jq -re .data.attachment.url "$work/upload"))\"}" >/dev/null
  ;;
verify)
  collection=$(json /api/collections.list --data '{}' | jq -re '.data[] | select(.name == "Kept collection") | .id') || { echo "the collection is gone" >&2; exit 1; }
  document=$(json /api/collections.documents --data "{\"id\": \"$collection\"}" | jq -re '.data[] | select(.title == "Kept document") | .id') || { echo "the document is gone" >&2; exit 1; }
  text=$(json /api/documents.info --data "{\"id\": \"$document\"}" | jq -re .data.text)
  echo "$text" | grep -q "Kept text" || { echo "the document lost its text: $text" >&2; exit 1; }
  file=$(echo "$text" | grep -o '/api/attachments.redirect?id=[0-9a-f-]*') || { echo "the document lost its file: $text" >&2; exit 1; }
  file=$(api "$file" -o /dev/null -w '%{redirect_url}')
  [ "$(api "/${file#*://*/}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
