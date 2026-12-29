#!/bin/sh
# A product with a picture and three of it in stock, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-sign-in-1" printenv ADMIN_PASSWORD)
image=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==
picture=files/productpictures/$(printf kept.png | base64)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
add() { api "objects/$1" --data "$2" | jq -re .created_object_id; }
case $1 in
seed)
  # The first page someone opens prepares the database.
  for _ in $(seq 30); do
    curl -fsS -m 60 -o /dev/null -u "admin:$password" "$url/" && api stock >/dev/null 2>&1 && break
    sleep 1
  done
  place=$(add locations '{"name": "Kept shelf"}')
  unit=$(add quantity_units '{"name": "Kept box", "name_plural": "Kept boxes"}')
  echo "$image" | base64 -d | curl -fsS -m 60 -u "admin:$password" -X PUT -H "Content-Type: application/octet-stream" --data-binary @- "$url/api/$picture"
  product=$(add products "{\"name\": \"Kept product\", \"location_id\": $place, \"qu_id_stock\": $unit, \"qu_id_purchase\": $unit, \"qu_id_consume\": $unit, \"qu_id_price\": $unit, \"picture_file_name\": \"kept.png\"}")
  api "stock/products/$product/add" --data '{"amount": 3, "best_before_date": "2030-01-31", "transaction_type": "purchase", "price": 1.5}' >/dev/null
  ;;
verify)
  stock=$(api stock | jq -ce '.[] | select(.product.name == "Kept product")') || { echo "the product is gone" >&2; exit 1; }
  echo "$stock" | jq -e '(.amount | tonumber) == 3 and .best_before_date == "2030-01-31" and .product.picture_file_name == "kept.png"' >/dev/null || { echo "its stock is another one: $stock" >&2; exit 1; }
  [ "$(api "$picture" | base64 -w 0)" = "$image" ] || { echo "its picture is gone" >&2; exit 1; }
  ;;
esac
