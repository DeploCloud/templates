#!/bin/sh
# A product with its picture, a customer and a payment key, through the app's own API.
set -eu
url=$2
settings=$(docker inspect "$3-evershop-admin-1" --format '{{range .Config.Env}}{{println .}}{{end}}')
email=$(echo "$settings" | sed -n 's/^ADMIN_EMAIL=//p')
password=$(echo "$settings" | sed -n 's/^ADMIN_PASSWORD=//p')
work=$(mktemp)
jar=$(mktemp)
trap 'rm -f "$work" "$jar"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work"
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
json admin/user/login --data "{\"email\": \"$email\", \"password\": \"$password\"}" | jq -e .data.sid >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  image=$(api api/images/kept -F "images=@$work;filename=kept.png;type=image/png" | jq -re '.data.files[0].url')
  json api/products --data "{\"name\": \"Kept product\", \"url_key\": \"kept-product\", \"sku\": \"KEPT-1\", \"price\": 12.5, \"qty\": 7, \"weight\": 1, \"status\": 1, \"visibility\": 1,
    \"group_id\": 1, \"manage_stock\": 1, \"stock_availability\": 1, \"no_shipping_required\": true, \"images\": [\"$image\"]}" >/dev/null
  json api/customers --data '{"full_name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  json api/settings --data '{"storeName": "Kept store", "stripeSecretKey": "kept-secret"}' >/dev/null
  ;;
verify)
  json api/admin/graphql --data '{"query": "{ setting { storeName stripeSecretKey } }"}' | jq -e '.data.setting | .storeName == "Kept store" and .stripeSecretKey == "kept-secret"' >/dev/null ||
    { echo "the settings are gone" >&2; exit 1; }
  product=$(json api/admin/graphql --data '{"query": "{ products { items { name sku url price { regular { value } } image { url } } } }"}' |
    jq -ce '.data.products.items[] | select(.sku == "KEPT-1" and .name == "Kept product" and .price.regular.value == 12.5)') || { echo "the product is gone" >&2; exit 1; }
  image=$(echo "$product" | jq -re .image.url) || { echo "its picture is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url$image" | cmp -s - "$work" || { echo "its picture lost its content: $product" >&2; exit 1; }
  page=$(echo "$product" | jq -re .url)
  curl -fsSL -m 60 "$url$page" | grep -q "Kept product" || { echo "the store does not show it" >&2; exit 1; }
  json api/customer/tokens --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.accessToken >/dev/null || { echo "the customer is gone" >&2; exit 1; }
  ;;
esac
