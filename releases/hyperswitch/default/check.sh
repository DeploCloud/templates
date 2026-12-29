#!/bin/sh
# A merchant and its customer, whose details are stored encrypted, through the app's own API.
set -eu
url=$2
admin=$(docker exec "$3-hyperswitch-router-1" printenv HYPERSWITCH_ADMIN_API_KEY)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "${auth:-Authorization: admin-api-key=$admin}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
# A key is shown only when it is made.
login() {
  key=$(api api_keys/kept_merchant --data '{"name": "Kept key", "expiration": "never"}' | jq -re .api_key) || { echo "the merchant is gone" >&2; exit 1; }
  auth="api-key: $key"
}
case $1 in
seed)
  api accounts --data '{"merchant_id": "kept_merchant", "merchant_name": "Kept merchant", "return_url": "https://kept.example.com"}' >/dev/null
  login
  api customers --data '{"customer_id": "kept_customer", "name": "Keeper", "email": "keeper@example.com", "description": "Kept text"}' >/dev/null
  ;;
verify)
  api accounts/kept_merchant | jq -e '.merchant_name == "Kept merchant"' >/dev/null || { echo "the merchant is gone" >&2; exit 1; }
  login
  api customers/kept_customer | jq -e '.name == "Keeper" and .email == "keeper@example.com" and .description == "Kept text"' >/dev/null || { echo "the customer is gone" >&2; exit 1; }
  ;;
esac
