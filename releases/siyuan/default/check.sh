#!/bin/sh
# A notebook with a page and the file it links to, through the app's own API.
set -eu
code=$(docker exec "$3-siyuan-1" printenv SIYUAN_ACCESS_AUTH_CODE)
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/api/$path" "$@" | jq -e 'if .code == 0 then . else error(.msg) end'
}
for _ in 1 2 3 4 5 6 7 8 9 10; do
  api system/loginAuth --data "{\"authCode\": \"$code\", \"rememberMe\": false}" >/dev/null 2>&1 && in=1 && break
  sleep 2
done
[ -n "${in:-}" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  book=$(api notebook/createNotebook --data '{"name": "Kept notebook"}' | jq -re .data.notebook.id)
  asset=$(echo "Kept file" | api asset/upload -F assetsDirPath=/assets/ -F "file[]=@-;filename=kept.txt" | jq -re '.data.succMap["kept.txt"]')
  # It opens a new notebook a moment after the answer.
  for _ in $(seq 20); do
    api filetree/createDocWithMd --data "{\"notebook\": \"$book\", \"path\": \"/Kept page\", \"markdown\": \"Kept text [kept]($asset)\"}" >/dev/null 2>&1 && break
    sleep 1
  done
  # It writes its files a moment after the answer.
  sleep 5
  ;;
verify)
  book=$(api notebook/lsNotebooks --data '{}' | jq -re '.data.notebooks[] | select(.name == "Kept notebook") | .id') || { echo "the notebook is gone" >&2; exit 1; }
  page=$(api filetree/getIDsByHPath --data "{\"notebook\": \"$book\", \"path\": \"/Kept page\"}" | jq -re '.data[0]') || { echo "the page is gone" >&2; exit 1; }
  text=$(api export/exportMdContent --data "{\"id\": \"$page\"}" | jq -re .data.content)
  echo "$text" | grep -q "Kept text" || { echo "its text is gone: $text" >&2; exit 1; }
  asset=$(echo "$text" | grep -o 'assets/[^)]*' | head -n 1)
  curl -fsS -m 30 -b "$jar" "$url/$asset" | grep -q "Kept file" || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
