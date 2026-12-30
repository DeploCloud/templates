#!/bin/sh
# A transaction in the ledger, a sheet, an import template and a setting, through the app's own API behind its password.
set -eu
url=$2
password=$(docker exec "$3-paisa-auth-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/api/config")" = 401 ] || { echo "it asks for no password" >&2; exit 1; }
case $1 in
seed)
  saved() { jq -e .saved >/dev/null || { echo "$1 is not saved" >&2; exit 1; }; }
  api config | jq -c '.config | .default_currency = "EUR"' | api config --data @- | jq -e .success >/dev/null
  api editor/save --data '{"name": "main.ledger", "operation": "overwrite",
    "content": "2026/01/02 Kept shop\n    Expenses:Kept    42 EUR\n    Assets:Checking\n"}' | saved "the ledger"
  api sheets/save --data '{"name": "kept.paisa", "operation": "create", "content": "kept = 42\n"}' | saved "the sheet"
  api templates/upsert --data '{"name": "Kept template", "content": "{{Kept}}"}' | saved "the template"
  ;;
verify)
  api config | jq -e '.config.default_currency == "EUR"' >/dev/null || { echo "the setting is gone" >&2; exit 1; }
  api editor/files | jq -e 'any(.files[]; .name == "main.ledger" and (.content | contains("Kept shop")))' >/dev/null || { echo "the ledger is gone" >&2; exit 1; }
  api transaction | jq -e 'any(.transactions[]; .payee == "Kept shop" and any(.postings[]; .account == "Expenses:Kept" and .amount == 42))' >/dev/null || { echo "the transaction is gone" >&2; exit 1; }
  api sheets/files | jq -e 'any(.files[]; .name == "kept.paisa" and .content == "kept = 42\n")' >/dev/null || { echo "the sheet is gone" >&2; exit 1; }
  api templates | jq -e 'any(.templates[]; .name == "Kept template" and .content == "{{Kept}}")' >/dev/null || { echo "the import template is gone" >&2; exit 1; }
  ;;
esac
