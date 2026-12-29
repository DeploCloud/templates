#!/bin/sh
# A camera, here a test picture the app makes itself, and one with its login, through the app's own API.
set -eu
url=$2
box=$3-go2rtc-1
password=$(docker inspect "$box" --format '{{json .Config.Cmd}}' | jq -re '.[-1] | capture("password: \"(?<it>[^\"]*)\"").it')
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/api/$path" "$@"
}
case $1 in
seed)
  api "streams?name=kept" -X PUT -G --data-urlencode "src=ffmpeg:virtual?video=testsrc&size=qcif#video=h264" >/dev/null
  api "streams?name=kept-door" -X PUT -G --data-urlencode "src=rtsp://keeper:Kept-by-Deplo-2026@192.0.2.1/door" >/dev/null
  ;;
verify)
  api streams | jq -e 'has("kept") and has("kept-door")' >/dev/null || { echo "the cameras are gone" >&2; exit 1; }
  api config | grep -q "rtsp://keeper:Kept-by-Deplo-2026@192.0.2.1/door" || { echo "the camera lost its login" >&2; exit 1; }
  type=$(api "frame.jpeg?src=kept" -o /dev/null -w '%{content_type}')
  [ "$type" = image/jpeg ] || { echo "the camera shows nothing: $type" >&2; exit 1; }
  ;;
esac
