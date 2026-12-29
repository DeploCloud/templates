#!/bin/sh
# An account and a memo, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() {
  token=$(api auth/signin --data '{"passwordCredentials": {"username": "keeper", "password": "Kept-by-Deplo-2026"}}' | jq -re .accessToken) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api users --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "role": "ADMIN"}' >/dev/null
  login
  api memos --data '{"content": "Kept text #kept", "visibility": "PRIVATE"}' >/dev/null
  ;;
verify)
  login
  api memos | jq -e '.memos[] | select(.content == "Kept text #kept" and .visibility == "PRIVATE")' >/dev/null || { echo "the memo is gone" >&2; exit 1; }
  ;;
esac
