#!/bin/sh
# A video of the user's own added from the import folder, marked as watched, in a playlist whose name holds the file's
# checksum. The app also asks youtube.com about the video, which is not there, and goes on with the file's own details.
set -eu
url=$2
app=$3-tube-archivist-1
channel=UCkeptkeptkeptkeptkeptke
video=KeptVideo01
host="Host: app.example.com"
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "$host" -H "Authorization: Token $token" -H "Content-Type: application/json" "$url/$path" "$@"
}
login=$(jq -n --arg password "$(docker exec "$app" printenv TA_PASSWORD)" '{username: "admin", password: $password}')
curl -fsS -m 30 -H "$host" -c "$jar" -H "Content-Type: application/json" "$url/api/user/login/" --data "$login" >/dev/null || { echo "cannot log in" >&2; exit 1; }
token=$(curl -fsS -m 30 -H "$host" -b "$jar" "$url/api/appsettings/token/" | jq -re .token)
sum() { api "media/stream/$channel/$video.mp4" | sha256sum | cut -c 1-64; }
case $1 in
seed)
  docker exec "$app" ffmpeg -v error -f lavfi -i testsrc=size=320x240:rate=10 -t 2 -pix_fmt yuv420p "/cache/import/Kept [$video].mp4"
  docker exec "$app" ffmpeg -v error -f lavfi -i testsrc=size=320x240 -frames:v 1 "/cache/import/Kept [$video].jpg"
  jq -n --arg id "$video" --arg channel "$channel" '{id: $id, title: "Kept video", description: "Kept text", channel_id: $channel, uploader: "Kept channel",
    upload_date: "20260131", thumbnail: "https://kept.example.com/kept.jpg", tags: [], categories: []}' | docker exec -i "$app" sh -c "cat >'/cache/import/Kept [$video].info.json'"
  task=$(api api/appsettings/manual-import/ --data '{"ignore_error": false, "prefer_local": false}' | jq -re .task_id)
  for _ in $(seq 60); do
    status=$(api "api/task/by-id/$task/" 2>/dev/null | jq -r .status) || status=waiting
    case $status in SUCCESS | FAILURE) break ;; esac
    sleep 2
  done
  [ "$status" = SUCCESS ] || { echo "the video was not added: $(api "api/task/by-id/$task/")" >&2; exit 1; }
  api api/watched/ --data "{\"id\": \"$video\", \"is_watched\": true}" >/dev/null
  playlist=$(api api/playlist/custom/ --data "{\"playlist_name\": \"Kept $(sum)\"}" | jq -re .playlist_id)
  api "api/playlist/custom/$playlist/" --data "{\"action\": \"create\", \"video_id\": \"$video\"}" >/dev/null
  ;;
verify)
  # Read by a search: the video's own page fails for a channel that youtube.com does not know.
  api "api/search/?query=video:kept" | jq -e --arg video "$video" '.results.video_results[] | select(.youtube_id == $video) | .title == "Kept video" and .description == "Kept text" and .player.watched' >/dev/null || { echo "the video is gone, or it is no longer marked as watched" >&2; exit 1; }
  api "api/playlist/?type=custom" | jq -e --arg name "Kept $(sum)" --arg video "$video" '.data[] | select(.playlist_name == $name) | .playlist_entries[] | select(.youtube_id == $video)' >/dev/null ||
    { echo "the playlist is gone, or the video's file changed" >&2; exit 1; }
  type=$(api "media/thumb/video/$video.jpg" -o /dev/null -w '%{content_type}') || { echo "the video's picture is gone" >&2; exit 1; }
  [ "$type" = image/jpeg ] || { echo "the video's picture is gone: $type" >&2; exit 1; }
  ;;
esac
