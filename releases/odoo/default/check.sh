#!/bin/sh
# A company database with a contact and a file, and a master password the owner changed, through the app's own pages.
# The master password is never "admin", Odoo's own default.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 200 -b "$jar" -c "$jar" "$url/$path" "$@"
}
# Changes the master password from the first to the second: Odoo refuses with an error when the first is wrong.
master() { web web/database/change_password -o /dev/null --data-urlencode "master_pwd=$1" --data-urlencode "master_pwd_new=$2" 2>/dev/null; }
call() {
  answer=$(web "$1" -H "Content-Type: application/json" --data "{\"jsonrpc\": \"2.0\", \"method\": \"call\", \"params\": $2}")
  echo "$answer" | jq -ce 'select(.error | not) | .result' || { echo "$1: $answer" >&2; return 1; }
}
model() { call "web/dataset/call_kw/$1/$2" "{\"model\": \"$1\", \"method\": \"$2\", \"args\": $3, \"kwargs\": {}}"; }
! master admin admin || { echo "the master password is admin" >&2; exit 1; }
case $1 in
seed)
  first=$(docker exec "$3-odoo-1" printenv MASTER_PASSWORD)
  web web/database/create -o /dev/null --data-urlencode "master_pwd=$first" -d name=kept -d login=keeper@example.com -d password=Kept-by-Deplo-2026 -d phone= -d lang=en_US -d country_code=
  master "$first" Kept-by-Deplo-2026 || { echo "the master password cannot be changed" >&2; exit 1; }
  model res.partner create '[{"name": "Kept contact", "email": "contact@example.com"}]' >/dev/null
  model ir.attachment create "[{\"name\": \"kept.txt\", \"raw\": \"$(printf 'Kept file' | base64)\"}]" >/dev/null
  ;;
verify)
  call web/session/authenticate '{"db": "kept", "login": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  model res.partner search_read '[[["name", "=", "Kept contact"]], ["email"]]' | jq -e '.[0].email == "contact@example.com"' >/dev/null || { echo "the contact is gone" >&2; exit 1; }
  id=$(model ir.attachment search_read '[[["name", "=", "kept.txt"]], ["name"]]' | jq -re '.[0].id') || { echo "the file is gone from the list" >&2; exit 1; }
  [ "$(web "web/content/$id?download=1")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  master Kept-by-Deplo-2026 Kept-by-Deplo-2026 || { echo "the master password is another one" >&2; exit 1; }
  ;;
esac
