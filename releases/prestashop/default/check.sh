#!/bin/sh
# A key for the shop's own API, a product with a picture made with it, and a customer who can log in.
set -eu
url=$2
key=KEPT0BY0DEPLO02026KEPT0BY0DEPLO0
sent=$(mktemp)
picture=$(mktemp)
trap 'rm -f "$sent" "$picture"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  web "api/$path" -u "$key:" "$@"
}
case $1 in
seed)
  # What the page Advanced Parameters > Webservice writes.
  docker exec -i -u www-data "$3-prestashop-1" php -- "$key" <<'PHP'
<?php
$_SERVER['HTTP_HOST'] = 'app.example.com';
require '/var/www/html/config/config.inc.php';
Configuration::updateValue('PS_WEBSERVICE', 1);
$access = new WebserviceKey();
$access->key = $argv[1];
$access->description = 'Kept key';
$access->active = true;
if (!$access->add()) exit(1);
$all = array_fill_keys(['GET', 'POST', 'PUT', 'DELETE', 'HEAD'], 'on');
if (!WebserviceKey::setPermissionForAccount($access->id, ['products' => $all, 'images' => $all, 'customers' => $all])) exit(1);
PHP
  python3 - >"$picture" <<'PY'
import struct, sys, zlib
chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
rows = b"".join(b"\0" + bytes((200, 40, 40)) * 64 for _ in range(64))
sys.stdout.buffer.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 64, 64, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
PY
  product=$(api "products?output_format=JSON" -H "Content-Type: text/xml" --data '<prestashop><product><id_category_default>2</id_category_default><price>42</price>
    <active>1</active><state>1</state><available_for_order>1</available_for_order><show_price>1</show_price><visibility>both</visibility>
    <name><language id="1">Kept product</language></name><link_rewrite><language id="1">kept-product</language></link_rewrite></product></prestashop>' | jq -re .product.id)
  api "images/products/$product" -o /dev/null -F "image=@$picture;filename=kept.png;type=image/png"
  api customers -o /dev/null -H "Content-Type: text/xml" --data '<prestashop><customer><passwd>Kept-by-Deplo-2026</passwd><lastname>Keeper</lastname><firstname>Kept</firstname>
    <email>keeper@example.com</email><active>1</active><id_default_group>3</id_default_group></customer></prestashop>'
  ;;
verify)
  product=$(api "products?output_format=JSON&display=full&filter%5Bname%5D=Kept%20product" | jq -ce '.products[] | select(.price | tonumber == 42)') || { echo "the product is gone, or the API key is refused" >&2; exit 1; }
  image=$(printf '%s' "$product" | jq -re '"images/products/\(.id)/\(.id_default_image)"')
  api "$image" -o "$picture" && python3 -c 'import sys; sys.exit(open(sys.argv[1], "rb").read(3) not in (b"\xff\xd8\xff", b"\x89PN"))' "$picture" || { echo "the product lost its picture" >&2; exit 1; }
  web login -o /dev/null -D "$sent" -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d submitLogin=1 -d back=
  # curl keeps no Secure cookie of a site it reaches over http, so the session goes by hand.
  cookies=$(sed -n 's/^set-cookie: \([^;]*\).*/\1/Ip' "$sent" | awk -F= '{last[$1] = $0} END {for (name in last) printf "%s; ", last[name]}')
  web identity -H "Cookie: $cookies" | grep -q 'value="keeper@example.com"' || { echo "the customer cannot log in" >&2; exit 1; }
  [ "$(web install/ -o /dev/null -w '%{http_code}' 2>/dev/null)" = 404 ] || { echo "anybody can open the installer" >&2; exit 1; }
  folder=$(docker exec "$3-prestashop-1" printenv PS_FOLDER_ADMIN)
  page=$folder/
  for _ in 1 2 3 4 5; do
    next=$(web "$page" -o "$picture" -w '%{redirect_url}')
    [ -n "$next" ] || break
    page=${next#*://*/}
  done
  grep -q 'type="password"' "$picture" || { echo "the back office does not open" >&2; exit 1; }
  ;;
esac
