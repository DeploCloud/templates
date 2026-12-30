#!/bin/sh
# The first setup in the browser, a service, a customer and their appointment, through the app's own API.
set -eu
url=$2/index.php
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -u keeper:Kept-by-Deplo-2026 -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  curl -fsS -m 60 -o /dev/null -c "$jar" "$url/installation"
  curl -fsS -m 120 -b "$jar" "$url/installation/perform" -d "csrf_token=$(awk '$6 == "csrf_cookie" {print $7}' "$jar")" \
    -d "admin[first_name]=Keeper" -d "admin[last_name]=Kept" -d "admin[email]=keeper@example.com" -d "admin[phone_number]=100" -d "admin[username]=keeper" -d "admin[password]=Kept-by-Deplo-2026" -d "admin[language]=english" \
    -d "company[company_name]=Kept company" -d "company[company_email]=keeper@example.com" -d "company[company_link]=https://kept.example.com" | jq -e .success >/dev/null
  service=$(api services --data '{"name": "Kept service", "duration": 30, "price": 7, "currency": "EUR", "slotInterval": 15, "attendantsNumber": 1}' | jq -re .id)
  customer=$(api customers --data '{"firstName": "Kept", "lastName": "Customer", "email": "customer@example.com", "phone": "200"}' | jq -re .id)
  provider=$(api providers | jq -re '.[0].id')
  api appointments --data "{\"start\": \"2099-01-05 10:00:00\", \"end\": \"2099-01-05 10:30:00\", \"notes\": \"Kept text\", \"customerId\": $customer, \"providerId\": $provider, \"serviceId\": $service}" >/dev/null
  ;;
verify)
  api settings/company_name | jq -e '.value == "Kept company"' >/dev/null || { echo "cannot log in, or the company is gone" >&2; exit 1; }
  service=$(api services | jq -re '.[] | select(.name == "Kept service") | .id') || { echo "the service is gone" >&2; exit 1; }
  customer=$(api customers | jq -re '.[] | select(.email == "customer@example.com") | .id') || { echo "the customer is gone" >&2; exit 1; }
  api appointments | jq -e --argjson service "$service" --argjson customer "$customer" 'any(.[]; .notes == "Kept text" and .start == "2099-01-05 10:00:00" and .serviceId == $service and .customerId == $customer)' >/dev/null ||
    { echo "the appointment is gone" >&2; exit 1; }
  ;;
esac
