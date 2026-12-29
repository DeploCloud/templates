#!/bin/sh
# An account and a document it uploaded, with its text and its tag, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "Authorization: Token ${token:-}" "$url/api/$path" "$@"
}
login() {
  token=$(curl -fsS -m 30 -H "Host: app.example.com" "$url/api/token/" -d username=keeper -d password=Kept-by-Deplo-2026 | jq -re .token) ||
    { echo "cannot log in" >&2; exit 1; }
}
document() { api "documents/?title_content=Kept" | jq -re '.results[] | select(.title == "Kept document" and (.content | contains("Kept text")) and (.tags | length) == 1) | .id'; }
case $1 in
seed)
  jar=$(mktemp)
  file=$(mktemp)
  trap 'rm -f "$jar" "$file"' EXIT
  csrf=$(curl -fsS -m 30 -H "Host: app.example.com" -c "$jar" "$url/accounts/signup/" | sed -n 's/.*name="csrfmiddlewaretoken" value="\([^"]*\)".*/\1/p' | head -n 1)
  curl -fsS -m 30 -H "Host: app.example.com" -b "csrftoken=$(awk '$6 ~ /csrftoken/ {print $7}' "$jar")" -o /dev/null "$url/accounts/signup/" --data-urlencode "csrfmiddlewaretoken=$csrf" \
    -d username=keeper -d email=keeper@example.com -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026
  login
  tag=$(api tags/ -d "name=Kept tag" | jq -re .id)
  echo "Kept text" >"$file"
  api documents/post_document/ -F "document=@$file;type=text/plain;filename=kept.txt" -F "title=Kept document" -F "tags=$tag" >/dev/null
  for _ in $(seq 60); do
    document >/dev/null 2>&1 && break
    sleep 2
  done
  ;;
verify)
  login
  id=$(document) || { echo "the document is gone" >&2; exit 1; }
  [ "$(api "documents/$id/download/?original=true")" = "Kept text" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
