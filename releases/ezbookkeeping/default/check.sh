#!/bin/sh
# An account with two-factor sign-in, whose secret the app stores, and an expense with a photo of its receipt, through the app's own API.
set -eu
url=$2
secret=KEPTBYDEPLOKEPTBYDEPLOKEPTBYDEPL
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Timezone-Offset: 0" -H "X-Timezone-Name: UTC" -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json="Content-Type: application/json"
code() {
  python3 -c 'import base64, hashlib, hmac, struct, sys, time
mac = hmac.new(base64.b32decode(sys.argv[1]), struct.pack(">Q", int(time.time()) // 30), hashlib.sha1).digest()
at = mac[-1] & 15
print("%06d" % ((struct.unpack(">I", mac[at:at + 4])[0] & 0x7FFFFFFF) % 1000000))' "$secret"
}
photo=$(mktemp)
trap 'rm -f "$photo"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$photo"
case $1 in
seed)
  token=$(api register.json -H "$json" --data '{"username": "keeper", "email": "keeper@example.com", "nickname": "Keeper", "password": "Kept-by-Deplo-2026",
    "language": "en", "defaultCurrency": "EUR", "firstDayOfWeek": 1, "categories": []}' | jq -re .result.token)
  account=$(api v1/accounts/add.json -H "$json" --data '{"name": "Kept account", "category": 1, "type": 1, "icon": "1", "color": "000000", "currency": "EUR", "balance": "0"}' | jq -re .result.id)
  parent=$(api v1/transaction/categories/add.json -H "$json" --data '{"name": "Kept group", "type": 2, "parentId": "0", "icon": "1", "color": "000000"}' | jq -re .result.id)
  category=$(api v1/transaction/categories/add.json -H "$json" --data "{\"name\": \"Kept category\", \"type\": 2, \"parentId\": \"$parent\", \"icon\": \"1\", \"color\": \"000000\"}" | jq -re .result.id)
  picture=$(api v1/transaction/pictures/upload.json -F "picture=@$photo;filename=kept.png;type=image/png" | jq -re .result.pictureId)
  api v1/transactions/add.json -H "$json" --data "{\"type\": 3, \"categoryId\": \"$category\", \"time\": $(date +%s), \"utcOffset\": 0, \"sourceAccountId\": \"$account\",
    \"destinationAccountId\": \"0\", \"sourceAmount\": 1234, \"destinationAmount\": 0, \"tagIds\": [], \"pictureIds\": [\"$picture\"], \"comment\": \"Kept expense\"}" >/dev/null
  api v1/users/2fa/enable/confirm.json -H "$json" --data "{\"secret\": \"$secret\", \"passcode\": \"$(code)\"}" >/dev/null
  ;;
verify)
  first=$(api authorize.json -H "$json" --data '{"loginName": "keeper", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  echo "$first" | jq -e .result.need2FA >/dev/null || { echo "two-factor sign-in is off" >&2; exit 1; }
  token=$(echo "$first" | jq -re .result.token)
  token=$(api 2fa/authorize.json -H "$json" --data "{\"passcode\": \"$(code)\"}" | jq -re .result.token) || { echo "the two-factor code is refused" >&2; exit 1; }
  api v1/accounts/list.json | jq -e 'any(.result[]; .name == "Kept account" and (.balance | tostring) == "-1234")' >/dev/null || { echo "the account or its balance is gone: $(api v1/accounts/list.json)" >&2; exit 1; }
  picture=$(api "v1/transactions/list/all.json?with_pictures=true" | jq -re '.result[] | select(.comment == "Kept expense" and .sourceAmount == 1234) | .pictures[0].originalUrl') || { echo "the expense is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/${picture#https://app.example.com/}" | cmp -s - "$photo" || { echo "its photo is gone" >&2; exit 1; }
  ;;
esac
