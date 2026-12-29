#!/bin/sh
# A database uploaded from the page, and the app's setting to open the last one when it starts.
set -eu
url=$2
box=$3-sqlitebrowser-1
password=$(docker exec "$box" printenv PASSWORD)
file=$(mktemp)
trap 'rm -f "$file"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
sql() { python3 -c 'import sqlite3, sys
with sqlite3.connect(sys.argv[1]) as db: print(*[text for (text,) in db.execute(sys.argv[2])])' "$file" "$1"; }
# Starts the app without a window and waits for it to open the database.
opens() {
  docker exec -i -u abc -e HOME=/config -e QT_QPA_PLATFORM=offscreen -e QT_QPA_PLATFORMTHEME= "$box" sh -s -- "$@" <<'SH'
sqlitebrowser "$@" >/tmp/kept.log 2>&1 &
for _ in $(seq 20); do
  sleep 1
  ls -l /proc/$!/fd 2>/dev/null | grep -q /kept.db && found=yes && break
done
kill $! 2>/dev/null
[ -n "${found:-}" ] || { cat /tmp/kept.log >&2; exit 1; }
SH
}
case $1 in
seed)
  sql "CREATE TABLE kept (text)" >/dev/null
  sql "INSERT INTO kept VALUES ('Kept text')" >/dev/null
  api upload -H "X-Upload-Path: kept.db" -H "Content-Type: application/octet-stream" --data-binary "@$file" >/dev/null
  opens -O General/autoLoadLastDBFileAtStartup=true /config/Desktop/kept.db || { echo "the app does not open the database" >&2; exit 1; }
  ;;
verify)
  api files/kept.db >"$file" || { echo "the database is gone" >&2; exit 1; }
  [ "$(sql "SELECT text FROM kept")" = "Kept text" ] || { echo "the database lost its row" >&2; exit 1; }
  opens || { echo "the app no longer opens it" >&2; exit 1; }
  ;;
esac
