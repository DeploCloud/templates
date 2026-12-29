#!/bin/sh
# A picture uploaded from the page and imported into the library, with its rating, title and tag. The running app is
# asked through its own Lua interface.
set -eu
url=$2
box=$3-darktable-1
password=$(docker exec "$box" printenv PASSWORD)
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
lua() {
  docker exec -u abc -e DBUS_SESSION_BUS_ADDRESS=unix:path=/config/.XDG/bus "$box" \
    gdbus call --session --dest org.darktable.service --object-path /darktable --method org.darktable.service.Remote.Lua "local d = require 'darktable'; $1"
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "the page asks for no password" >&2; exit 1; }
n=0
until lua "return 'ready'" 2>/dev/null | grep -q ready; do
  n=$((n + 1))
  [ $n -lt 45 ] || { lua "return 'ready'" >&2 || true; echo "darktable does not answer" >&2; exit 1; }
  sleep 2
done
case $1 in
seed)
  echo $png | base64 -d | api upload -H "X-Upload-Path: kept.png" -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null
  file=$(docker exec "$box" find /config -name kept.png -not -path '*/.XDG/*' | head -n 1)
  lua "local i = d.database.import('$file'); i.rating = 4; i.title = 'Kept title'; d.tags.attach(d.tags.create('kept'), i); return i.filename" >/dev/null
  ;;
verify)
  found=$(lua "for _, i in ipairs(d.database) do if i.filename == 'kept.png' then local t = ''; for _, g in ipairs(i:get_tags()) do t = t .. ' ' .. g.name end; return i.title .. ', ' .. i.rating .. ',' .. t end end; return 'none'")
  case $found in
  *"Kept title, 4,"*" kept"*) ;;
  *) echo "the picture is not in the library, or lost its rating, title or tag: $found" >&2; exit 1 ;;
  esac
  [ "$(api files/kept.png | base64 -w 0)" = $png ] || { echo "the picture's file is gone" >&2; exit 1; }
  ;;
esac
