#!/bin/sh
# A page with its history and an uploaded picture, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-mediawiki-1" printenv MW_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
api() { curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/api.php?format=json&formatversion=2" "$@"; }
token() { api -d action=query -d meta=tokens -d "type=$1" | jq -re ".query.tokens.$1token"; }
touch "$work/jar"
answer=$(api -d action=clientlogin -d username=Admin --data-urlencode "password=$password" --data-urlencode loginreturnurl=https://app.example.com/ --data-urlencode "logintoken=$(token login)")
echo "$answer" | jq -e '.clientlogin.status == "PASS"' >/dev/null || { echo "cannot log in: $answer" >&2; exit 1; }
case $1 in
seed)
  csrf=$(token csrf)
  for text in "First text" "Kept text"; do
    answer=$(api -d action=edit -d "title=Kept page" --data-urlencode "text=$text" -d "summary=Kept change" --data-urlencode "token=$csrf")
    echo "$answer" | jq -e '.edit.result == "Success"' >/dev/null || { echo "the page is not saved: $answer" >&2; exit 1; }
  done
  answer=$(api -F action=upload -F filename=Kept.png -F ignorewarnings=1 -F "file=@$work/kept.png;type=image/png" -F "token=$csrf")
  echo "$answer" | jq -e '.upload.result == "Success"' >/dev/null || { echo "the picture is not saved: $answer" >&2; exit 1; }
  ;;
verify)
  history=$(api -d action=query -d prop=revisions -d "titles=Kept page" -d rvslots=main -d "rvprop=content|comment|user" -d rvlimit=5)
  echo "$history" | jq -e '.query.pages[0].revisions | length == 2 and .[0].slots.main.content == "Kept text" and .[1].slots.main.content == "First text" and all(.[]; .user == "Admin" and .comment == "Kept change")' >/dev/null ||
    { echo "the page or its history is gone: $history" >&2; exit 1; }
  file=$(api -d action=query -d prop=imageinfo -d titles=File:Kept.png -d iiprop=url | jq -re '.query.pages[0].imageinfo[0].url') || { echo "the picture is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Host: app.example.com" "$url/${file#https://app.example.com/}" | cmp -s - "$work/kept.png" || { echo "the picture lost its file" >&2; exit 1; }
  ;;
esac
