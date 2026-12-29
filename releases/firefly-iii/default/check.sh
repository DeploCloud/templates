#!/bin/sh
# An account with an expense and its receipt, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
form() { web "$1" | sed -n 's/.*name="_token"[^>]*value="\([^"]*\)".*/\1/p' | head -n 1; }
# Opening these pages of the profile prepares the keys for the API.
enter() {
  path=$1
  shift
  web "$path" -o /dev/null --data-urlencode "_token=$(form "$path")" -d email=keeper@example.com -d password=Kept-by-Deplo-2026 "$@"
  web profile -o /dev/null
  csrf=$(web profile/oauth | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p' | head -n 1)
  [ -n "$csrf" ] || csrf=$(form profile/oauth)
  token=$(web oauth/personal-access-tokens -H "X-CSRF-TOKEN: $csrf" -H "Content-Type: application/json" -H "Accept: application/json" --data '{"name": "Kept key"}' | jq -re .accessToken) ||
    { echo "cannot log in" >&2; exit 1; }
}
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "X-Forwarded-Proto: https" -H "Authorization: Bearer $token" -H "Accept: application/json" "$url/api/v1/$path" "$@"
}
json="Content-Type: application/json"
case $1 in
seed)
  enter register -d password_confirmation=Kept-by-Deplo-2026
  account=$(api accounts -H "$json" --data '{"name": "Kept account", "type": "asset", "account_role": "defaultAsset", "currency_code": "EUR"}' | jq -re .data.id)
  journal=$(api transactions -H "$json" --data "{\"transactions\": [{\"type\": \"withdrawal\", \"date\": \"2026-01-02\", \"amount\": \"42.50\", \"description\": \"Kept expense\", \"source_id\": \"$account\", \"destination_name\": \"Kept shop\"}]}" |
    jq -re '.data.attributes.transactions[0].transaction_journal_id')
  receipt=$(api attachments -H "$json" --data "{\"filename\": \"kept.txt\", \"attachable_type\": \"TransactionJournal\", \"attachable_id\": \"$journal\"}" | jq -re .data.id)
  printf 'Kept file' | api "attachments/$receipt/upload" -H "Content-Type: application/octet-stream" --data-binary @-
  ;;
verify)
  enter login
  api transactions | jq -e 'any(.data[].attributes.transactions[]; .description == "Kept expense" and (.amount | tonumber) == 42.5 and .destination_name == "Kept shop")' >/dev/null || { echo "the expense is gone" >&2; exit 1; }
  receipt=$(api attachments | jq -re '.data[] | select(.attributes.filename == "kept.txt") | .id') || { echo "the receipt is gone" >&2; exit 1; }
  [ "$(api "attachments/$receipt/download" -H "Accept: */*")" = "Kept file" ] || { echo "the receipt lost its file" >&2; exit 1; }
  ;;
esac
