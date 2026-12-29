#!/bin/sh
# An account and a command of its history, through the API the app syncs with.
set -eu
url=$2
host=01934567-89ab-7cde-8f01-23456789abcd
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Token ${token:-}" -H "Content-Type: application/json" "$url/$path" "$@"
}
case $1 in
seed)
  token=$(api register --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .session)
  # The computer encrypts before it sends: the server only ever holds texts like these.
  api api/v0/record --data "[{
    \"id\": \"01934567-89ab-7cde-8f01-23456789abce\", \"idx\": 0, \"host\": {\"id\": \"$host\", \"name\": \"\"}, \"timestamp\": 1735689600000000000,
    \"version\": \"v0\", \"tag\": \"history\", \"data\": {\"data\": \"Kept command\", \"content_encryption_key\": \"Kept key\"}
  }]"
  ;;
verify)
  token=$(api login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .session) || { echo "cannot log in" >&2; exit 1; }
  api "api/v0/record/next?host=$host&tag=history&count=10" | jq -e 'length == 1 and .[0].data == {data: "Kept command", content_encryption_key: "Kept key"}' >/dev/null ||
    { echo "the history is gone" >&2; exit 1; }
  ;;
esac
