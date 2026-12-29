#!/bin/sh
# An account with a purchase, and an export of them kept as a file, through the app's own API.
set -eu
url=$2/api/v1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Forwarded-Proto: https" ${token:+-H "Authorization: Bearer $token"} "$url/$path" "$@"
}
device='"device": {"device_id": "kept", "device_name": "Kept", "device_type": "web", "os_version": "1", "app_version": "1"}'
# until_done <path>: the work goes on in the background.
until_done() {
  for _ in $(seq 60); do
    status=$(api "$1" | jq -r '(.data // .).status')
    case $status in complete* | failed) break ;; esac
    sleep 2
  done
  case $status in complete*) ;; *) echo "$1 is $status: $(api "$1")" >&2; exit 1 ;; esac
}
token=
case $1 in
seed)
  token=$(api auth/signup -H "Content-Type: application/json" --data "{\"user\": {\"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026!\", \"first_name\": \"Keeper\", \"last_name\": \"Kept\"}, $device}" | jq -re .access_token)
  cat >"$work/kept.ndjson" <<'JSON'
{"type": "Account", "data": {"id": "1", "name": "Kept account", "balance": "100.00", "currency": "USD", "accountable_type": "Depository", "accountable": {"subtype": "checking"}, "status": "active"}}
{"type": "Transaction", "data": {"id": "2", "account_id": "1", "date": "2026-01-15", "amount": "42.17", "currency": "USD", "name": "Kept purchase", "notes": "Kept text"}}
JSON
  import=$(api imports -F type=SureImport -F publish=true -F "file=@$work/kept.ndjson;type=application/x-ndjson" | jq -re .data.id)
  until_done "imports/$import"
  until_done "family_exports/$(api family_exports -X POST | jq -re '(.data // .).id')"
  ;;
verify)
  token=$(api auth/login -H "Content-Type: application/json" --data "{\"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026!\", $device}" | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
  api accounts | jq -e 'any(.accounts[]; .name == "Kept account")' >/dev/null || { echo "the account is gone" >&2; exit 1; }
  api transactions | jq -e 'any(.transactions[]; .name == "Kept purchase" and .notes == "Kept text" and (.amount | contains("42.17")))' >/dev/null || { echo "the purchase is gone" >&2; exit 1; }
  export=$(api family_exports | jq -re '(.data // .family_exports)[0].id') || { echo "the export is gone" >&2; exit 1; }
  api "family_exports/$export/download" -o "$work/kept.zip" || { echo "the export's file is gone" >&2; exit 1; }
  unzip -p "$work/kept.zip" transactions.csv | grep -q "Kept purchase" || { echo "the export lost its content" >&2; exit 1; }
  ;;
esac
