#!/bin/sh
# A client with a file, an invoice to them, and a payment method with its secret, through the app's own API.
set -eu
url=$2
email=$(docker exec "$3-invoiceninja-1" printenv IN_USER_EMAIL)
password=$(docker exec "$3-invoiceninja-1" printenv IN_PASSWORD)
custom=54faab2ab6e3223dbe848b1686490baa
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Requested-With: XMLHttpRequest" -H "X-Api-Token: ${token:-}" -H "X-Api-Password: $password" "$url/api/v1/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
# The first minutes after a start it may still answer that it is not ready.
for _ in $(seq 20); do
  token=$(json login --data "{\"email\": \"$email\", \"password\": \"$password\"}" | jq -re '.data[0].token.token') && break
  sleep 3
done
[ -n "$token" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  client=$(json clients --data '{"name": "Kept client", "contacts": [{"first_name": "Kept", "last_name": "Keeper", "email": "keeper@example.com"}]}' | jq -re .data.id)
  api "clients/$client/upload" -o /dev/null -F _method=PUT -F "documents[]=Kept file;filename=kept.txt;type=text/plain"
  json invoices --data "{\"client_id\": \"$client\", \"number\": \"KEPT-1\", \"line_items\": [{\"product_key\": \"Kept work\", \"quantity\": 2, \"cost\": 21}]}" >/dev/null
  json company_gateways --data "{\"gateway_key\": \"$custom\", \"config\": \"{\\\"name\\\": \\\"Kept payment\\\", \\\"text\\\": \\\"Kept-by-Deplo-2026\\\"}\"}" >/dev/null
  ;;
verify)
  client=$(api "clients?name=Kept%20client&include=documents" | jq -ce '.data[] | select(.name == "Kept client" and .contacts[0].email == "keeper@example.com")') || { echo "the client is gone" >&2; exit 1; }
  file=$(printf '%s' "$client" | jq -re '.documents[] | select(.name == "kept.txt") | .id') || { echo "the client lost the file" >&2; exit 1; }
  [ "$(api "documents/$file/download")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  api "invoices?number=KEPT-1" | jq -e '.data[] | select(.number == "KEPT-1" and .amount == 42 and .line_items[0].product_key == "Kept work")' >/dev/null || { echo "the invoice is gone" >&2; exit 1; }
  # The app keeps this encrypted with its key.
  api company_gateways | jq -e --arg key "$custom" '.data[] | select(.gateway_key == $key) | .config | fromjson | .text == "Kept-by-Deplo-2026"' >/dev/null || { echo "the payment method lost its secret" >&2; exit 1; }
  ;;
esac
