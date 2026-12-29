#!/bin/sh
# A camera (a test picture the app draws itself), an event with its snapshot, a saved clip of the recording and a second
# admin, who sees them all, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
login() {
  # The admin's password is set a moment after the start.
  for _ in $(seq 20); do
    api api/login --data "{\"user\": \"$1\", \"password\": \"$2\"}" >/dev/null 2>&1 && return
    sleep 3
  done
  echo "cannot log in as $1" >&2
  exit 1
}
event() { api "api/events?camera=kept" | jq -re 'first(.[] | select(.label == "kept" and .has_snapshot and .end_time != null)) | .id'; }
clip() { api api/exports | jq -re 'first(.[] | select(.name == "Kept clip" and .in_progress == false)) | .video_path'; }
wait_for() {
  for _ in $(seq 40); do
    "$1" >/dev/null 2>&1 && return
    sleep 2
  done
  echo "no $1: $(api "api/events?camera=kept"), $(api api/exports), $(docker exec "$project-frigate-1" tail -n 15 /dev/shm/logs/frigate/current)" >&2
  exit 1
}
project=$3
case $1 in
seed)
  login admin "$(docker exec "$3-frigate-1" printenv ADMIN_PASSWORD)"
  api api/users --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "role": "admin"}' >/dev/null
  api api/config/set -X PUT --data '{"requires_restart": 0, "update_topic": "config/cameras/kept/add", "config_data": {"cameras": {"kept": {
    "ffmpeg": {
      "hwaccel_args": [],
      "inputs": [{"path": "testsrc=size=320x240:rate=5", "input_args": "-re -f lavfi", "roles": ["detect", "record"]}],
      "output_args": {"record": "-f segment -segment_time 10 -segment_format mp4 -reset_timestamps 1 -strftime 1 -c:v libx264 -pix_fmt yuv420p -g 5 -an"}
    },
    "detect": {"enabled": false, "width": 320, "height": 240, "fps": 5},
    "record": {"enabled": true, "continuous": {"days": 1}},
    "snapshots": {"enabled": true}
  }}}}' >/dev/null
  start=$(date +%s)
  sleep 40
  api api/events/kept/kept/create --data '{"duration": 5, "include_recording": true}' >/dev/null
  wait_for event
  answer=$(api "api/export/kept/start/$start/end/$(date +%s)" --data '{"name": "Kept clip"}') || { echo "no clip: $answer" >&2; exit 1; }
  wait_for clip
  ;;
verify)
  login keeper Kept-by-Deplo-2026
  api api/config | jq -e '.cameras.kept.record.enabled' >/dev/null || { echo "the camera is gone" >&2; exit 1; }
  id=$(event) || { echo "the event is gone" >&2; exit 1; }
  [ "$(api "api/events/$id/snapshot.jpg" -o /dev/null -w '%{content_type}')" = image/jpeg ] || { echo "its snapshot is gone" >&2; exit 1; }
  video=$(clip) || { echo "the clip is gone" >&2; exit 1; }
  size=$(api "${video#/media/frigate/}" -o /dev/null -w '%{size_download}') || { echo "the clip lost its video" >&2; exit 1; }
  [ "$size" -gt 10000 ] || { echo "the clip's video is empty: $size" >&2; exit 1; }
  ;;
esac
