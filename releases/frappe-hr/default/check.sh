#!/bin/sh
# The setup wizard, then an employee with a day at work, a private file and a stored secret, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 200 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
add() { api "resource/$1" -H "Content-Type: application/json" --data "$2" | jq -re .data.name; }
find() { api "resource/$1" -G --data-urlencode "filters=[[\"$2\",\"=\",\"$3\"]]" --data-urlencode 'fields=["*"]' | jq -ce '.data[0] // empty' | grep .; }
login() { api method/login --data-urlencode "usr=$1" --data-urlencode "pwd=$2" >/dev/null; }
case $1 in
seed)
  login Administrator "$(docker exec "$3-frappe-hr-1" printenv ADMIN_PASSWORD)"
  api method/frappe.desk.page.setup_wizard.setup_wizard.setup_complete --data-urlencode 'args={
    "language": "English", "country": "United States", "timezone": "America/New_York", "currency": "USD",
    "full_name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026",
    "company_name": "Kept company", "company_abbr": "KC", "chart_of_accounts": "Standard", "fy_start_date": "2026-01-01", "fy_end_date": "2026-12-31"
  }' >/dev/null
  login keeper@example.com Kept-by-Deplo-2026
  employee=$(add Employee '{"first_name": "Kept employee", "company": "Kept company", "gender": "Female", "date_of_birth": "1990-01-31", "date_of_joining": "2020-01-31"}')
  add Attendance "{\"employee\": \"$employee\", \"attendance_date\": \"2026-01-30\", \"status\": \"Present\", \"docstatus\": 1}" >/dev/null
  add "Connected%20App" '{"provider_name": "Kept app", "client_id": "keeper", "client_secret": "kept-secret"}' >/dev/null
  printf 'Kept file' | api method/upload_file -F "file=@-;type=text/plain;filename=kept.txt" -F is_private=1 -F doctype=Employee -F "docname=$employee" >/dev/null
  ;;
verify)
  login keeper@example.com Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }
  employee=$(find Employee first_name "Kept employee" | jq -re .name) || { echo "the employee is gone" >&2; exit 1; }
  find Attendance employee "$employee" | jq -e '.status == "Present" and .docstatus == 1' >/dev/null || { echo "the day at work is gone" >&2; exit 1; }
  path=$(find File attached_to_name "$employee" | jq -re .file_url) || { echo "the file is not listed" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -b "$jar" "$url$path")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  app=$(find "Connected%20App" provider_name "Kept app" | jq -re .name) || { echo "the connected app is gone" >&2; exit 1; }
  api method/frappe.client.get_password -G --data-urlencode "doctype=Connected App" -d "name=$app" -d fieldname=client_secret | jq -e '.message == "kept-secret"' >/dev/null || { echo "its secret is gone" >&2; exit 1; }
  ;;
esac
