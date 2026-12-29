#!/bin/sh
# A vendor with a bill and the file attached to it, through the app's own API and pages.
# Not an invoice: the app asks its maker's server before it makes one.
set -eu
url=$2
email=$(docker exec "$3-akaunting-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-akaunting-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
file=$(mktemp)
trap 'rm -f "$jar" "$file"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "$email:$password" -H "Host: app.example.com" -H "Accept: application/json" "$url/api/$path" "$@"
}
page() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url/$path" "$@"
}
picture() {
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d
}
for _ in $(seq 60); do
  api ping >/dev/null 2>&1 && ready=1 && break
  sleep 3
done
[ -n "${ready:-}" ] || { echo "cannot log in: $(curl -s -m 30 -H "Host: app.example.com" -u "$email:$password" "$url/api/ping" | head -c 500)" >&2; exit 1; }
case $1 in
seed)
  category=$(api categories?search=type:expense | jq -re '.data[0].id')
  contact=$(api "contacts?search=type:vendor" -F type=vendor -F "name=Kept vendor" -F currency_code=USD -F enabled=1 | jq -re .data.id)
  picture | api "documents?search=type:bill" -F type=bill -F document_number=KEPT-1 -F status=draft -F "issued_at=2026-01-01 00:00:00" -F "due_at=2026-02-01 00:00:00" \
    -F currency_code=USD -F currency_rate=1 -F "contact_id=$contact" -F "contact_name=Kept vendor" -F "category_id=$category" -F amount=0 \
    -F "items[0][name]=Kept item" -F "items[0][quantity]=2" -F "items[0][price]=21" -F "attachment[]=@-;filename=kept.png;type=image/png" >/dev/null
  ;;
verify)
  bill=$(api documents?search=type:bill | jq -ce '.data[] | select(.document_number == "KEPT-1")') || { echo "the bill is gone" >&2; exit 1; }
  printf '%s\n' "$bill" | jq -e '.amount == 42 and .contact.name == "Kept vendor" and .items.data[0].name == "Kept item"' >/dev/null || { echo "the bill lost its lines: $bill" >&2; exit 1; }
  token=$(page auth/login | grep -o '"csrfToken":"[^"]*' | cut -d '"' -f 4)
  page auth/login -H "X-CSRF-TOKEN: $token" --data-urlencode "email=$email" --data-urlencode "password=$password" | jq -e .success >/dev/null || { echo "cannot sign in" >&2; exit 1; }
  token=$(page 1/wizard/companies | grep -o '"csrfToken":"[^"]*' | cut -d '"' -f 4)
  page 1/wizard/finish -X PATCH -H "X-CSRF-TOKEN: $token" >/dev/null
  page "1/uploads/$(printf '%s\n' "$bill" | jq -r '.attachment[0].id')" -o "$file"
  picture | cmp -s - "$file" || { echo "the attached file is gone" >&2; exit 1; }
  ;;
esac
