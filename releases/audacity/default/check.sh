#!/bin/sh
# A clip uploaded from the page and saved as a project from the app's own window, and where the app saves by default.
set -eu
url=$2
box=$3-audacity-1
password=$(docker exec "$box" printenv PASSWORD)
clip=$(mktemp)
trap 'rm -f "$clip"' EXIT
python3 -c 'import math, struct, sys, wave
with wave.open(sys.argv[1], "wb") as clip:
    clip.setparams((1, 2, 44100, 0, "NONE", ""))
    clip.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(i / 17))) for i in range(88200)))' "$clip"
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
desktop() {
  docker exec -i -u abc -e HOME=/config -e DISPLAY=:0 -e QT_QPA_PLATFORM=xcb "$box" bash -s "$@" <<'SH'
settings=/config/.config/Audacity/Audacity4.ini
# The app shows a star after the name of a project that is not saved.
window() {
  for _ in $(seq 60); do
    id=$(xdotool search --name "$1" 2>/dev/null | tail -n 1)
    [ -z "$id" ] || return 0
    sleep 1
  done
  echo "no window named $1" >&2
  return 1
}
open() {
  /opt/audacity/AppRun "$1" >/tmp/kept.log 2>&1 &
  window "$2" && sleep 4
}
case $1 in
save)
  open /config/Desktop/kept.wav '^kept \* - Audacity' || exit 1
  # Saves on this computer from now on, not in the cloud. The app reads it when it starts.
  pkill -f bin/audacity4portable
  sleep 3
  sed -i '/^lastUsedSaveLocationType=/d; /^shouldAskSaveLocationType=/d' $settings
  grep -q '^\[project\]$' $settings || printf '\n[project]\n' >>$settings
  sed -i 's/^\[project\]$/&\nlastUsedSaveLocationType=1\nshouldAskSaveLocationType=false/' $settings
  open /config/Desktop/kept.wav '^kept \* - Audacity' || exit 1
  xdotool windowactivate "$id"
  sleep 1
  xdotool key --clearmodifiers ctrl+s
  window '^Save project' || exit 1
  sleep 2
  xdotool key --clearmodifiers ctrl+a
  xdotool type /config/Desktop/kept.aup4
  sleep 1
  xdotool key Return
  window '^kept +- Audacity'
  ;;
open)
  grep -q '^lastUsedSaveLocationType=1$' $settings || { echo "the app forgot where it saves" >&2; exit 1; }
  open /config/Desktop/kept.aup4 '^kept +- Audacity'
  ;;
esac
SH
}
case $1 in
seed)
  api upload -H "X-Upload-Path: kept.wav" -H "Content-Type: application/octet-stream" --data-binary "@$clip" >/dev/null
  desktop save || { echo "the app does not save the project" >&2; exit 1; }
  ;;
verify)
  api files/kept.wav | cmp -s - "$clip" || { echo "the clip is gone" >&2; exit 1; }
  api files/kept.aup4 -o /dev/null || { echo "the project is gone" >&2; exit 1; }
  desktop open || { echo "the app no longer opens the project" >&2; exit 1; }
  ;;
esac
