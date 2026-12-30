#!/bin/sh
# An account and a memo with a file, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/$base/$path" "$@"
}
# 26.10 moved the API from /api/v1 to /api.
base=api/v1
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/api/v1/memos")" != 410 ] || base=api
login() {
  token=$(api auth/signin --data '{"passwordCredentials": {"username": "keeper", "password": "Kept-by-Deplo-2026"}}' | jq -re .accessToken) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api users --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "role": "ADMIN"}' >/dev/null
  login
  memo=$(api memos --data '{"content": "Kept text #kept", "visibility": "PRIVATE"}' | jq -re .name)
  api attachments --data "{\"filename\": \"kept.txt\", \"type\": \"text/plain\", \"content\": \"$(printf 'Kept file' | base64)\", \"memo\": \"$memo\"}" >/dev/null
  ;;
verify)
  login
  file=$(api memos | jq -re '.memos[] | select(.content == "Kept text #kept" and .visibility == "PRIVATE") | .attachments[0].name') || { echo "the memo is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -H "Authorization: Bearer $token" "$url/file/$file/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
