#!/bin/sh
# The first setup, a customer with an invoice, an expense with its receipt, a company logo and the mail password,
# through the app's own API.
set -eu
url=$2
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -sS --fail-with-body -m 120 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Accept: application/json" -H "company: 1" \
    -H "Authorization: Bearer ${token:-}" "$url/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
api() {
  path=$1
  shift
  web "api/v1/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
login() {
  token=$(json auth/login --data "{\"username\": \"$1\", \"password\": \"$2\", \"device_name\": \"kept\"}" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  database=$(api installation/database/config | jq -ce '.config + {app_url: "https://app.example.com", app_locale: "en"}')
  json installation/database/config --data "$database" | jq -e .success >/dev/null
  login admin@invoiceshelf.com invoiceshelf@123
  json me -X PUT --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  json company -X PUT --data '{"name": "Kept company", "address": {"country_id": 1}}' >/dev/null
  json installation/wizard-step --data '{"profile_complete": "COMPLETED"}' >/dev/null
  json company/upload-logo --data "$(jq -n --arg data "data:image/png;base64,$png" '{company_logo: ({name: "kept.png", $data} | tojson)}')" >/dev/null
  json mail/config --data '{"mail_driver": "smtp", "mail_host": "mail.example.com", "mail_port": "587", "mail_username": "keeper", "mail_password": "Kept-by-Deplo-2026",
    "mail_encryption": "tls", "from_name": "Keeper", "from_mail": "keeper@example.com"}' >/dev/null
  customer=$(json customers --data '{"name": "Kept customer", "email": "customer@example.com", "currency_id": 13}' | jq -re .data.id)
  json invoices --data "{\"customer_id\": $customer, \"invoice_number\": \"KEPT-1\", \"invoice_date\": \"2026-01-02\", \"due_date\": \"2026-02-02\", \"currency_id\": 13,
    \"exchange_rate\": 1, \"discount\": 0, \"discount_val\": 0, \"discount_type\": \"fixed\", \"sub_total\": 4200, \"total\": 4200, \"tax\": 0, \"template_name\": \"invoice1\", \"taxes\": [],
    \"items\": [{\"name\": \"Kept work\", \"description\": \"\", \"quantity\": 2, \"price\": 2100, \"discount\": 0, \"discount_val\": 0, \"discount_type\": \"fixed\", \"tax\": 0, \"total\": 4200}]}" >/dev/null
  category=$(json categories --data '{"name": "Kept category"}' | jq -re .data.id)
  echo $png | base64 -d >"$work/kept.png"
  api expenses -F expense_date=2026-01-02 -F "expense_category_id=$category" -F amount=700 -F currency_id=13 -F "notes=Kept expense" -F "attachment_receipt=@$work/kept.png;type=image/png" >/dev/null
  ;;
verify)
  login keeper@example.com Kept-by-Deplo-2026
  logo=$(api current-company | jq -re '.data | select(.name == "Kept company") | .logo') || { echo "the company or its logo is gone" >&2; exit 1; }
  [ "$(web "${logo#https://*/}" | base64 -w 0)" = $png ] || { echo "the logo lost its file: $logo" >&2; exit 1; }
  invoice=$(api invoices | jq -re '.data[] | select(.invoice_number == "KEPT-1" and .total == 4200 and .customer.name == "Kept customer") | .id') || { echo "the invoice is gone" >&2; exit 1; }
  api "invoices/$invoice" >"$work/invoice"
  jq -e '.data.items[0].name == "Kept work"' "$work/invoice" >/dev/null || { echo "the invoice lost its lines" >&2; exit 1; }
  web "invoices/pdf/$(jq -re .data.unique_hash "$work/invoice")" -o "$work/pdf"
  # The app puts a few lines before the document.
  head -c 1024 "$work/pdf" | grep -aq '%PDF-' || { echo "the invoice makes no PDF: $(head -c 300 "$work/pdf" | tr -d '\0')" >&2; exit 1; }
  expense=$(api expenses | jq -re '.data[] | select(.notes == "Kept expense" and .amount == 700) | .id') || { echo "the expense is gone" >&2; exit 1; }
  [ "$(api "expenses/$expense/show/receipt" | base64 -w 0)" = $png ] || { echo "its receipt is gone" >&2; exit 1; }
  api mail/config | jq -e '.mail_host == "mail.example.com" and .mail_password == "Kept-by-Deplo-2026"' >/dev/null || { echo "the mail password is gone" >&2; exit 1; }
  ;;
esac
