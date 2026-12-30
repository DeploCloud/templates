#!/bin/sh
# An account with a picture, and a private gist with its history and a comment, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url$path" "$@"
}
# Sends a form of the page it is on.
form() {
  page=$1
  path=$2
  shift 2
  csrf=$(web "$page" | grep -o 'name="_csrf"[^>]*' | sed -n 's/.*value="\([^"]*\)".*/\1/p' | head -n 1)
  web "$path" -H "X-CSRF-Token: $csrf" -o "$work/answer" "$@"
}
login() {
  form /-/login /-/login -d username=keeper -d password=Kept-by-Deplo-2026
  web /-/settings | grep -q 'value="keeper"' || { echo "cannot log in" >&2; exit 1; }
}
token() {
  form /-/settings/access-tokens /-/settings/access-tokens -d "name=$1" -d scope_gist=2 -d scope_user=2
  web /-/settings/access-tokens -o "$work/answer"
  token=$(grep -oE 'og_[A-Za-z0-9_-]+' "$work/answer" | head -n 1)
  [ -n "$token" ] || { echo "no access token: $(sed 's/<[^>]*>//g' "$work/answer" | grep -v '^ *$' | head -n 60)" >&2; exit 1; }
}
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  form /-/register /-/register -d username=keeper -d password=Kept-by-Deplo-2026
  login
  echo "$picture" | base64 -d >"$work/kept.png"
  form /-/settings /-/settings/avatar -F "avatar=@$work/kept.png;type=image/png"
  token seed
  id=$(api gists --data '{"title": "Kept gist", "description": "Kept text", "visibility": "private", "files": {"kept.txt": {"content": "First text"}}}' | jq -re .id)
  api "gists/$id" -X PATCH --data '{"files": {"kept.txt": {"content": "Kept file"}}}' >/dev/null
  api "gists/$id/comments" --data '{"body": "Kept comment"}' >/dev/null
  ;;
verify)
  login
  token "verify $(date +%s)"
  id=$(api gists | jq -re '.[] | select(.title == "Kept gist" and .description == "Kept text" and .visibility == "private") | .id') || { echo "the gist is gone" >&2; exit 1; }
  api "gists/$id" | jq -e '.files["kept.txt"].content == "Kept file"' >/dev/null || { echo "its file is gone" >&2; exit 1; }
  first=$(api "gists/$id/commits" | jq -re 'if length == 2 then last | .version else empty end') || { echo "its history is gone: $(api "gists/$id/commits")" >&2; exit 1; }
  [ "$(api "gists/$id/files/$first/kept.txt")" = "First text" ] || { echo "its first version is gone" >&2; exit 1; }
  api "gists/$id/comments" | jq -e 'any(.[]; .body == "Kept comment")' >/dev/null || { echo "the comment is gone" >&2; exit 1; }
  avatar=$(api user | jq -re .avatar_url)
  [ "$(curl -fsS -m 30 "$url/${avatar#*://*/}" | base64 -w 0)" = "$picture" ] || { echo "the picture is gone: $avatar" >&2; exit 1; }
  ;;
esac
