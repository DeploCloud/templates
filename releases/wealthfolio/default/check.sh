#!/bin/sh
# An account with a deposit and a stored secret, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-wealthfolio-1" printenv WEALTHFOLIO_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
api auth/login --data "{\"password\": \"$password\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  account=$(api accounts --data '{"name": "Kept account", "accountType": "CASH", "currency": "USD", "isDefault": false, "isActive": true}' | jq -re .id)
  api activities --data "{\"accountId\": \"$account\", \"activityType\": \"DEPOSIT\", \"activityDate\": \"2026-01-02\", \"amount\": \"1234.5\", \"currency\": \"USD\", \"comment\": \"Kept text\"}" >/dev/null
  api secrets --data '{"secretKey": "kept", "secret": "kept-secret"}'
  ;;
verify)
  account=$(api accounts | jq -re '.[] | select(.name == "Kept account") | .id') || { echo "the account is gone" >&2; exit 1; }
  api activities/search --data '{"page": 0, "pageSize": 10}' |
    jq -e --arg account "$account" 'any(.data[]; .accountId == $account and (.amount | tonumber) == 1234.5 and .comment == "Kept text")' >/dev/null || { echo "the deposit is gone" >&2; exit 1; }
  api "secrets?secretKey=kept" | jq -e '. == "kept-secret"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
