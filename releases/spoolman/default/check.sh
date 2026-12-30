#!/bin/sh
# A spool with its filament, vendor, a field of the user's own and a setting, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-spoolman-auth-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/api/v1/spool")" = 401 ] || { echo "it lets in who does not sign in" >&2; exit 1; }
case $1 in
seed)
  api field/spool/kept --data '{"name": "Kept field", "field_type": "text"}' >/dev/null
  vendor=$(api vendor --data '{"name": "Kept vendor"}' | jq -re .id)
  filament=$(api filament --data "{\"name\": \"Kept filament\", \"vendor_id\": $vendor, \"material\": \"PLA\", \"density\": 1.24, \"diameter\": 1.75, \"weight\": 1000, \"color_hex\": \"26AA12\"}" | jq -re .id)
  spool=$(api spool --data "{\"filament_id\": $filament, \"location\": \"Kept shelf\", \"comment\": \"Kept text\", \"extra\": {\"kept\": \"\\\"Kept value\\\"\"}}" | jq -re .id)
  api "spool/$spool/use" -X PUT --data '{"use_weight": 260}' >/dev/null
  api setting/currency --data '"\"CHF\""' >/dev/null
  ;;
verify)
  api spool | jq -e 'any(.[]; .filament.vendor.name == "Kept vendor" and .filament.name == "Kept filament" and .filament.color_hex == "26AA12"
    and .location == "Kept shelf" and .comment == "Kept text" and .used_weight == 260 and .remaining_weight == 740 and .extra.kept == "\"Kept value\"")' >/dev/null ||
    { echo "the spool is gone" >&2; exit 1; }
  api setting/currency | jq -e '.value == "\"CHF\""' >/dev/null || { echo "the setting is gone" >&2; exit 1; }
  ;;
esac
