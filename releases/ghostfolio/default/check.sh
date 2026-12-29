#!/bin/sh
# The first user, an account with its balance and two activities, through the app's own API.
# The app makes the user's security token: this script notes it in one of the app's volumes.
set -eu
url=$2
notes=$3-ghostfolio-redis-1
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() {
  key=$(docker exec "$notes" cat /data/kept-token 2>/dev/null) || { echo "there is no user" >&2; exit 1; }
  token=$(api auth/anonymous --data "{\"accessToken\": \"$key\"}" | jq -re .authToken) || { echo "cannot log in" >&2; exit 1; }
}
activity() {
  api activities --data "{\"accountId\": \"$account\", \"dataSource\": \"MANUAL\", \"currency\": \"USD\", \"date\": \"2026-01-05T00:00:00.000Z\", \"type\": \"$1\", \"symbol\": \"$2\", \"quantity\": $3, \"unitPrice\": $4, \"fee\": 0, \"comment\": \"Kept comment\"}" >/dev/null
}
case $1 in
seed)
  api user --data '{}' | jq -re 'select(.role == "ADMIN") | .accessToken' | docker exec -i "$notes" sh -c 'cat >/data/kept-token'
  login
  account=$(api accounts --data '{"name": "Kept account", "currency": "USD", "balance": 1234.5, "platformId": null}' | jq -re .id)
  activity BUY "Kept house" 2 1500
  activity INTEREST "Kept interest" 1 12.5
  ;;
verify)
  login
  api accounts | jq -e 'any(.accounts[]; .name == "Kept account" and .balance == 1234.5)' >/dev/null || { echo "the account is gone" >&2; exit 1; }
  api activities | jq -e '(.activities | length) == 2 and any(.activities[]; .type == "BUY" and .quantity == 2 and .unitPrice == 1500 and .account.name == "Kept account" and .comment == "Kept comment")
    and any(.activities[]; .type == "INTEREST" and .unitPrice == 12.5)' >/dev/null || { echo "the activities are gone: $(api activities)" >&2; exit 1; }
  ;;
esac
