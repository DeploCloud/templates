#!/bin/sh
# An account with a file, a share with a password and the password another app opens the files with, through the app's own API.
set -eu
url=$2
json="Content-Type: application/json"
api() {
  path=$1
  shift
  answer=$(curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v4/$path" "$@")
  echo "$answer" | jq -ce 'select(.code == 0)' || { echo "$path: $answer" >&2; return 1; }
}
login() {
  token=$(api session/token -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.token.access_token) ||
    { echo "cannot log in" >&2; exit 1; }
}
dav() { api "devices/dav?page_size=10" | jq -re '.data.accounts[] | select(.name == "Kept phone") | .password'; }
case $1 in
seed)
  api user -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "language": "en-US"}' >/dev/null
  login
  api devices/dav -X PUT -H "$json" --data '{"uri": "cloudreve://my/", "name": "Kept phone"}' >/dev/null
  printf 'Kept file' | curl -fsS -m 60 -u "keeper@example.com:$(dav)" -H "Content-Type: text/plain" -X PUT --data-binary @- "$url/dav/kept.txt"
  api share -X PUT -H "$json" --data '{"uri": "cloudreve://my/kept.txt", "is_private": true, "password": "keptsecret"}' >/dev/null
  ;;
verify)
  login
  password=$(dav) || { echo "the other app's password is gone" >&2; exit 1; }
  file=$(curl -fsS -m 60 -u "keeper@example.com:$password" "$url/dav/kept.txt") || { echo "the other app cannot read the file" >&2; exit 1; }
  [ "$file" = "Kept file" ] || { echo "the file is gone: $file" >&2; exit 1; }
  api "share?page_size=10" | jq -e 'any(.data.shares[]; .name == "kept.txt" and .password == "keptsecret")' >/dev/null || { echo "the share is gone" >&2; exit 1; }
  ;;
esac
