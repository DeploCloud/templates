#!/bin/sh
# A guest's account and a picture of a room, through the app's own web service, which the admin turns on first.
set -eu
url=$2
app=$3-qloapps-1
key=KEPTBYDEPLO2026KEPTBYDEPLO2026KE
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -H "Cookie: ${session:-}" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  web "webservice/dispatcher.php?url=$path" -u "$key:" "$@"
}
case $1 in
seed)
  page=$(web "backoffice/index.php?controller=AdminLogin" -D "$work/headers" -d ajax=1 -d submitLogin=1 -d redirect=AdminWebservice \
    --data-urlencode "email=$(docker exec "$app" printenv ADMIN_EMAIL)" --data-urlencode "passwd=$(docker exec "$app" printenv ADMIN_PASSWORD)" | jq -re .redirect) || { echo "the admin cannot log in" >&2; exit 1; }
  page=backoffice/index.php?${page#*\?}
  # curl keeps no secure cookie on a plain connection. Of two with one name the last counts.
  session=$(tr -d '\r' <"$work/headers" | sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p' | awk -F = '{last[$1] = $0} END {for (name in last) printf "%s; ", last[name]}')
  web "$page" -o /dev/null -d PS_WEBSERVICE=1 -d submitOptionswebservice_account=1
  web "$page&addwebservice_account" -o /dev/null -d submitAddwebservice_account=1 -d "key=$key" -d "description=Kept key" -d active=1 \
    -d "resources[customers][GET]=on" -d "resources[customers][POST]=on" -d "resources[images][GET]=on" -d "resources[images][POST]=on"
  api customers -o /dev/null --data '<?xml version="1.0" encoding="UTF-8"?><prestashop><customer>
    <firstname>Keeper</firstname><lastname>Kept</lastname><email>keeper@example.com</email><phone>5550100</phone><passwd>Kept-by-Deplo-2026</passwd><active>1</active><id_default_group>3</id_default_group>
  </customer></prestashop>'
  python3 - "$work/kept.png" <<'PY'
import struct, sys, zlib
part = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
rows = (b"\0" + b"\x20\x80\x40" * 64) * 64
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 64, 64, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(rows)) + part(b"IEND", b""))
PY
  api images/room_types/1 -o /dev/null -F "image=@$work/kept.png;type=image/png"
  ;;
verify)
  web "index.php?controller=authentication" -d ajax=true -d SubmitLogin=1 -d email=keeper@example.com -d passwd=Kept-by-Deplo-2026 >"$work/login"
  jq -e '.hasError == false' "$work/login" >/dev/null || { echo "the guest cannot log in: $(head -c 300 "$work/login")" >&2; exit 1; }
  picture=$(api images/room_types/1 | grep -o 'images/room_types/1/[0-9]*' | sort -t / -k 4 -n | tail -n 1)
  [ -n "$picture" ] || { echo "the web service is gone" >&2; exit 1; }
  # The rooms come with bigger pictures of their own.
  api "$picture" -o "$work/picture"
  file "$work/picture" | grep -Eq '64 ?x ?64' || { echo "the room's picture is gone: $(file "$work/picture")" >&2; exit 1; }
  ;;
esac
