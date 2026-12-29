#!/bin/sh
# A project and its clip uploaded from the page, opened in the app, which remembers it among the recent files.
set -eu
url=$2
box=$3-shotcut-1
password=$(docker exec "$box" printenv PASSWORD)
clip=$(mktemp)
trap 'rm -f "$clip"' EXIT
python3 -c 'import math, struct, sys, wave
with wave.open(sys.argv[1], "wb") as clip:
    clip.setparams((1, 2, 48000, 0, "NONE", ""))
    clip.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(i / 17))) for i in range(96000)))' "$clip"
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
# A second window of the app, with the project in its title once it is open.
opens() {
  docker exec -i -u abc -e HOME=/config -e DISPLAY=:0 -e QT_QPA_PLATFORM=xcb "$box" sh -s <<'SH'
/app/shotcut/shotcut /config/Desktop/kept.mlt >/tmp/kept.log 2>&1 &
for _ in $(seq 60); do
  sleep 1
  xdotool search --name 'kept\.mlt' >/dev/null 2>&1 && found=yes && sleep 3 && break
done
pkill -f 'bin/shotcut /config/Desktop/kept.mlt'
[ -n "${found:-}" ] || { tail -n 20 /tmp/kept.log >&2; exit 1; }
SH
}
case $1 in
seed)
  api upload -H "X-Upload-Path: kept.wav" -H "Content-Type: application/octet-stream" --data-binary "@$clip" >/dev/null
  api upload -H "X-Upload-Path: kept.mlt" -H "Content-Type: application/octet-stream" --data-binary '<?xml version="1.0" standalone="no"?>
<mlt LC_NUMERIC="C" version="7.43.0" title="Shotcut version 26.11.15" producer="main_bin">
  <profile description="automatic" width="1920" height="1080" progressive="1" sample_aspect_num="1" sample_aspect_den="1" display_aspect_num="16" display_aspect_den="9" frame_rate_num="25" frame_rate_den="1" colorspace="709"/>
  <chain id="chain0" out="00:00:01.960">
    <property name="length">00:00:02.000</property>
    <property name="resource">kept.wav</property>
    <property name="mlt_service">avformat-novalidate</property>
    <property name="shotcut:caption">Kept clip</property>
  </chain>
  <playlist id="main_bin">
    <property name="xml_retain">1</property>
    <entry producer="chain0" in="00:00:00.000" out="00:00:01.960"/>
  </playlist>
</mlt>' >/dev/null
  opens || { echo "the app does not open the project" >&2; exit 1; }
  ;;
verify)
  docker exec "$box" cat /config/.local/share/Meltytech/Shotcut/recent.ini | grep -q "^recent=.*/config/Desktop/kept.mlt" || { echo "the app forgot its recent files" >&2; exit 1; }
  api files/kept.mlt | grep -q "Kept clip" || { echo "the project is gone" >&2; exit 1; }
  api files/kept.wav | cmp -s - "$clip" || { echo "its clip is gone" >&2; exit 1; }
  opens || { echo "the app no longer opens the project" >&2; exit 1; }
  ;;
esac
