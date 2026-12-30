#!/bin/sh
# The first setup, a transaction with its receipt, an access token and a backup, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf '%%PDF-1.4\nKept receipt\n%%%%EOF\n' >"$work/kept.pdf"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
kept() { api "transactions?q=Kept" | jq -ce '.items[] | select(.description == "Kept purchase" and (.amount | tonumber) == 12.34)'; }
case $1 in
seed)
  token=$(json setup/create-admin --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "name": "Keeper", "currency": "EUR", "language": "en"}' | jq -re .access_token)
  account=$(api accounts | jq -re '.[0].id')
  # The token is shown once: the note holds it to use it again later.
  key=$(json access-tokens --data "{\"name\": \"Kept token\", \"scopes\": $(api access-tokens/scopes | jq -c .scopes)}" | jq -re .token)
  id=$(json transactions --data "{\"description\": \"Kept purchase\", \"amount\": 12.34, \"date\": \"2026-01-04\", \"type\": \"debit\", \"account_id\": \"$account\", \"notes\": \"$key\"}" | jq -re .id)
  api "transactions/$id/attachments" -F "file=@$work/kept.pdf;type=application/pdf" >/dev/null
  api backups/run -X POST >/dev/null
  ;;
verify)
  token=$(api auth/login --data-urlencode username=keeper@example.com -d password=Kept-by-Deplo-2026 | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
  item=$(kept) || { echo "the transaction is gone: $(api transactions)" >&2; exit 1; }
  id=$(echo "$item" | jq -re .id)
  file=$(api "transactions/$id/attachments" | jq -re '.[] | select(.filename == "kept.pdf") | .id') || { echo "the receipt is gone" >&2; exit 1; }
  api "transactions/$id/attachments/$file" | cmp -s - "$work/kept.pdf" || { echo "the receipt lost its file" >&2; exit 1; }
  backup=$(api backups | jq -re '.[0].id') || { echo "the backup is gone" >&2; exit 1; }
  api "backups/$backup/download" -o "$work/kept.zip"
  python3 -m zipfile -t "$work/kept.zip" >/dev/null || { echo "the backup does not open" >&2; exit 1; }
  token=$(echo "$item" | jq -re .notes)
  kept >/dev/null || { echo "the access token does not work any more" >&2; exit 1; }
  ;;
esac
