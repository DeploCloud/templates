#!/bin/sh
# An account, a customer with a private file and a stored secret, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
file=$(mktemp)
trap 'rm -f "$jar" "$file"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
add() { api "resource/$1" -H "Content-Type: application/json" --data "$2" >/dev/null; }
login() { api method/login --data-urlencode "usr=$1" --data-urlencode "pwd=$2" >/dev/null; }
# The first start still makes the site, every other one migrates it.
for _ in $(seq 54); do
  [ "$(docker inspect -f '{{.State.Status}}' "$3-create-site-1")" = exited ] && api method/ping >/dev/null 2>&1 && break
  sleep 5
done
case $1 in
seed)
  password=$(docker exec "$3-frontend-1" printenv ADMIN_PASSWORD)
  login Administrator "$password"
  add User '{"email": "keeper@example.com", "first_name": "Keeper", "new_password": "Kept-by-Deplo-2026", "send_welcome_email": 0,
    "roles": [{"role": "System Manager"}, {"role": "Sales User"}, {"role": "Sales Master Manager"}]}'
  login keeper@example.com Kept-by-Deplo-2026
  add Customer '{"customer_name": "Kept customer", "customer_type": "Company"}'
  add "Connected%20App" '{"provider_name": "Kept app", "client_id": "keeper", "client_secret": "kept-secret"}'
  printf 'Kept file' >"$file"
  api method/upload_file -F "file=@$file;type=text/plain;filename=kept.txt" -F is_private=1 -F doctype=Customer -F "docname=Kept customer" >/dev/null
  ;;
verify)
  login keeper@example.com Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }
  api "resource/Customer/Kept%20customer" | jq -e '.data.customer_type == "Company"' >/dev/null || { echo "the customer is gone" >&2; exit 1; }
  path=$(api "resource/File" -G --data-urlencode 'filters=[["attached_to_name","=","Kept customer"]]' --data-urlencode 'fields=["file_url"]' | jq -re '.data[0].file_url') || { echo "the file is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -b "$jar" "$url$path")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  app=$(api "resource/Connected%20App" -G --data-urlencode 'filters=[["provider_name","=","Kept app"]]' | jq -re '.data[0].name') || { echo "the connected app is gone" >&2; exit 1; }
  api method/frappe.client.get_password -G --data-urlencode "doctype=Connected App" -d "name=$app" -d fieldname=client_secret | jq -e '.message == "kept-secret"' >/dev/null || { echo "its secret is gone" >&2; exit 1; }
  ;;
esac
