#!/bin/sh
# An item with a price, a stock and a picture, made with the generated password; the public one must stay refused.
set -eu
url=$2
password=$(docker exec "$3-open-source-pos-guard-1" printenv ADMIN_PASSWORD)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
call() {
  path=$1
  shift
  curl -sS -m 200 -b "$dir/jar" -c "$dir/jar" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
sign_in() { call login -o /dev/null -w '%{http_code} %{redirect_url}' --data-urlencode "username=admin" --data-urlencode "password=$1"; }
# The first sign-in creates the tables, then the app replaces its public password; it allows five attempts a minute.
for _ in $(seq 12); do
  answer=$(sign_in "$password")
  case $answer in *home) break ;; esac
  sleep 13
done
case $answer in *home) ;; *) echo "cannot log in: $answer" >&2; exit 1 ;; esac
case $1 in
seed)
  token=$(call items | grep -A 1 'const csrf_token = function' | grep -oE '[0-9a-f]{32,}' | head -n 1)
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$dir/kept.png"
  answer=$(call items/save -H "X-Requested-With: XMLHttpRequest" -F "csrf_ospos_v4=$token" -F "name=Kept item" -F "category=Kept" -F "description=" -F "item_number=KEPT-1" \
    -F "cost_price=1" -F "unit_price=20.26" -F "reorder_level=1" -F "receiving_quantity=1" -F "quantity_1=7" -F "tax_names[]=" -F "tax_percents[]=" -F "items_image=@$dir/kept.png;type=image/png")
  echo "$answer" | jq -e '.success' >/dev/null || { echo "the item is not saved: $answer" >&2; exit 1; }
  ;;
verify)
  answer=$(call "items/search?search=Kept&limit=10&offset=0&order=asc&sort=items.item_id")
  echo "$answer" | jq -e 'any(.rows[]; .name == "Kept item" and .item_number == "KEPT-1" and (.unit_price | contains("20.26")) and (.quantity | tostring | startswith("7")))' >/dev/null ||
    { echo "the item is gone: $answer" >&2; exit 1; }
  [ "$(call uploads/item_pics/kept.png | base64 -w 0)" = iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== ] || { echo "its picture is gone" >&2; exit 1; }
  rm "$dir/jar"
  while answer=$(sign_in pointofsale) && [ "${answer%% *}" = 429 ]; do sleep 13; done
  case $answer in *home) echo "the public password opens the app" >&2; exit 1 ;; esac
  ;;
esac
