#!/bin/sh
# An account and its organization with a customer and an entry in its books, through the app's own API.
set -eu
# The domain sends /api to a second service.
url=http://$(docker inspect "$3-bigcapital-server-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):3000
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "organization-id: ${organization:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
for _ in $(seq 30); do
  api auth/meta >/dev/null 2>&1 && break
  sleep 2
done
login() {
  answer=$(api auth/signin --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  token=$(echo "$answer" | jq -re .access_token)
  organization=$(echo "$answer" | jq -re .organization_id)
}
case $1 in
seed)
  api auth/signup --data '{"first_name": "Keeper", "last_name": "Kept", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  api organization/build --data '{"name": "Kept organization", "location": "IT", "base_currency": "EUR", "timezone": "Europe/Rome", "fiscal_year": "january", "language": "en"}' >/dev/null
  for _ in $(seq 60); do
    ! accounts=$(api accounts 2>/dev/null) || break
    sleep 2
  done
  api customers --data '{"customer_type": "business", "currency_code": "EUR", "company_name": "Kept customer", "display_name": "Kept customer"}' >/dev/null
  from=$(echo "$accounts" | jq -re '[(.accounts? // .)[] | select(.account_type == "cash" or .account_type == "bank")][0].id')
  to=$(echo "$accounts" | jq -re '[(.accounts? // .)[] | select(.account_type == "expense")][0].id')
  api manual-journals --data "{\"date\": \"2026-01-05\", \"journal_number\": \"KEPT-1\", \"reference\": \"Kept entry\", \"description\": \"Kept text\", \"publish\": true, \"currency_code\": \"EUR\",
    \"entries\": [{\"index\": 1, \"credit\": 77, \"debit\": 0, \"account_id\": $from}, {\"index\": 2, \"credit\": 0, \"debit\": 77, \"account_id\": $to}]}" >/dev/null
  ;;
verify)
  login
  api customers | jq -e 'any(.data[]; .display_name == "Kept customer")' >/dev/null || { echo "the customer is gone" >&2; exit 1; }
  api manual-journals | jq -e 'any(.data[]; .journal_number == "KEPT-1" and (.amount | tonumber) == 77)' >/dev/null || { echo "the entry in the books is gone" >&2; exit 1; }
  ;;
esac
