#!/bin/sh
# A customer with an invoice and its PDF, the key of a payment provider and the key that signs webhooks, through the app's own API.
set -eu
# The API is a second service: the domain sends its paths there.
url=http://$(docker inspect "$3-lago-api-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):3000
given() { docker inspect "$1-lago-migrate-1" | jq -re --arg name "$2=" '.[0].Config.Env[] | select(startswith($name)) | ltrimstr($name)'; }
email=$(given "$3" LAGO_ORG_USER_EMAIL)
password=$(given "$3" LAGO_ORG_USER_PASSWORD)
curl() { command curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$@"; }
# graph <query> [variables]
graph() {
  variables=${2:-}
  jq -n --arg query "$1" --argjson variables "${variables:-null}" '{$query, $variables}' |
    curl "$url/graphql" -H "Content-Type: application/json" -H "Authorization: Bearer ${token:-}" -H "x-lago-organization: ${organization:-}" --data @- |
    jq -ce 'if .errors then (.errors | tostring | halt_error) else .data end'
}
api() {
  path=$1
  shift
  curl -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
# file <address>: follows it on this server.
file() {
  next=$1
  for _ in 1 2 3; do
    to=$(curl -o "$work" -w '%{redirect_url}' "$url/${next#*://*/}")
    [ -n "$to" ] || return 0
    next=$to
  done
}
work=$(mktemp)
trap 'rm -f "$work"' EXIT
session=$(graph 'mutation($input: LoginUserInput!) { loginUser(input: $input) { token user { organizations { id } } } }' \
  "$(jq -n --arg email "$email" --arg password "$password" '{input: {$email, $password}}')") || { echo "cannot log in" >&2; exit 1; }
token=$(echo "$session" | jq -re .loginUser.token)
organization=$(echo "$session" | jq -re '.loginUser.user.organizations[0].id')
id=$(graph '{ apiKeys { collection { id } } }' | jq -re '.apiKeys.collection[0].id')
key=$(graph 'query($id: ID!) { apiKey(id: $id) { value } }' "{\"id\": \"$id\"}" | jq -re .apiKey.value)
signer=$(api webhooks/json_public_key | jq -re .webhook.public_key | sha256sum | cut -d ' ' -f 1)
case $1 in
seed)
  graph 'mutation($input: AddCashfreePaymentProviderInput!) { addCashfreePaymentProvider(input: $input) { id } }' \
    '{"input": {"code": "kept", "name": "Kept provider", "clientId": "kept-client", "clientSecret": "kept-secret-k3p"}}' >/dev/null
  api customers --data "{\"customer\": {\"external_id\": \"kept\", \"name\": \"Kept customer\", \"currency\": \"EUR\", \"country\": \"IT\", \"legal_number\": \"$signer\"}}" >/dev/null
  api add_ons --data '{"add_on": {"name": "Kept service", "code": "kept", "amount_cents": 12300, "amount_currency": "EUR"}}' >/dev/null
  invoice=$(api invoices --data '{"invoice": {"external_customer_id": "kept", "currency": "EUR", "fees": [{"add_on_code": "kept", "units": 2}]}}' | jq -re .invoice.lago_id)
  # The answer has the file once it is written.
  for _ in $(seq 40); do
    api "invoices/$invoice/download_pdf" -X POST | jq -e .invoice.file_url >/dev/null 2>&1 && exit
    sleep 3
  done
  echo "the invoice gets no PDF: $(api "invoices/$invoice")" >&2
  exit 1
  ;;
verify)
  api customers/kept | jq -e --arg signer "$signer" '.customer | .name == "Kept customer" and .legal_number == $signer' >/dev/null ||
    { echo "the customer is gone, or webhooks are signed with another key" >&2; exit 1; }
  invoice=$(api "invoices?external_customer_id=kept" | jq -ce '.invoices[] | select(.status == "finalized" and .total_amount_cents == 24600)') || { echo "the invoice is gone" >&2; exit 1; }
  file "$(echo "$invoice" | jq -re .file_url)" || { echo "its PDF is gone" >&2; exit 1; }
  [ "$(head -c 4 "$work")" = %PDF ] || { echo "its PDF is no PDF any more" >&2; exit 1; }
  # It shows only the end of a secret.
  graph '{ paymentProviders { collection { ... on CashfreeProvider { code clientId clientSecret } } } }' |
    jq -e 'any(.paymentProviders.collection[]; .code == "kept" and .clientId == "kept-client" and (.clientSecret | endswith("k3p")))' >/dev/null ||
    { echo "the payment provider or its secret is gone" >&2; exit 1; }
  ;;
esac
