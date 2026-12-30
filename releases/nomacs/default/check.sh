#!/bin/sh
# A picture uploaded from the page and opened in the app, which remembers it among the recent files.
set -eu
url=$2
box=$3-nomacs-1
password=$(docker exec "$box" printenv PASSWORD)
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
opens() {
  docker exec -i -u abc -e HOME=/config -e DISPLAY=:0 -e QT_QPA_PLATFORM=xcb "$box" sh -s <<'SH'
/opt/nomacs/AppRun /config/Desktop/kept.png >/tmp/kept.log 2>&1 &
for _ in $(seq 45); do
  sleep 1
  xdotool search --name '^kept\.png.* 1 x 1' >/dev/null 2>&1 && found=yes && sleep 2 && break
  # The first time it asks for a language.
  welcome=$(xdotool search --name '^Welcome$' 2>/dev/null | tail -n 1)
  [ -z "$welcome" ] || { xdotool windowactivate "$welcome"; sleep 1; xdotool key Return; }
done
[ -n "${found:-}" ] || { xdotool search --name . getwindowname %@ >&2; tail -n 20 /tmp/kept.log >&2; }
pkill -f 'AppRun.wrapped /config/Desktop/kept.png'
[ -n "${found:-}" ]
SH
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "the page asks for no password" >&2; exit 1; }
case $1 in
seed)
  echo $png | base64 -d | api upload -H "X-Upload-Path: kept.png" -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null
  opens || { echo "the app does not open the picture" >&2; exit 1; }
  ;;
verify)
  [ "$(api files/kept.png | base64 -w 0)" = $png ] || { echo "the picture is gone" >&2; exit 1; }
  docker exec "$box" cat "/config/.config/nomacs/Image Lounge.conf" | grep -q '^recentFiles=.*/config/Desktop/kept.png' || { echo "the app forgot its recent files" >&2; exit 1; }
  opens || { echo "the app no longer opens the picture" >&2; exit 1; }
  ;;
esac
