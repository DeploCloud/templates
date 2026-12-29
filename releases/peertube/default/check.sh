#!/bin/sh
# An uploaded video in a private playlist, through the app's own API.
set -eu
url=$2
container=$3-peertube-1
password=$(docker exec "$container" printenv PT_INITIAL_ROOT_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
get() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  get "api/v1/$path" "$@"
}
client=$(curl -fsS -m 30 -H "Host: app.example.com" "$url/api/v1/oauth-clients/local")
token=$(curl -sS -m 30 -H "Host: app.example.com" "$url/api/v1/users/token" -d grant_type=password -d response_type=code -d username=root --data-urlencode "password=$password" \
  -d "client_id=$(echo "$client" | jq -r .client_id)" -d "client_secret=$(echo "$client" | jq -r .client_secret)" | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  docker exec "$container" ffmpeg -v error -f lavfi -i testsrc=size=320x240:rate=10 -t 2 -pix_fmt yuv420p -f mp4 -movflags frag_keyframe+empty_moov - >"$work/kept.mp4"
  channel=$(api users/me | jq -re '.videoChannels[0].id')
  video=$(api videos/upload -F "videofile=@$work/kept.mp4;type=video/mp4" -F "name=Kept video" -F "description=Kept text" -F "channelId=$channel" -F privacy=1 -F waitTranscoding=true | jq -re .video.id)
  playlist=$(api video-playlists -F "displayName=Kept playlist" -F privacy=3 | jq -re .videoPlaylist.id)
  api "video-playlists/$playlist/videos" -d "videoId=$video" >/dev/null
  for _ in $(seq 60); do
    state=$(api "videos/$video" | jq -r .state.label)
    [ "$state" != Published ] || exit 0
    sleep 2
  done
  echo "the video is not published: $state" >&2
  exit 1
  ;;
verify)
  playlist=$(api accounts/root/video-playlists | jq -re '.data[] | select(.displayName == "Kept playlist") | .id') || { echo "the playlist is gone" >&2; exit 1; }
  video=$(api "video-playlists/$playlist/videos" | jq -re '.data[0].video | select(.name == "Kept video") | .id') || { echo "the video is gone from the playlist" >&2; exit 1; }
  file=$(api "videos/$video" | jq -ce 'select(.description == "Kept text" and .state.id == 1) | (.files + [.streamingPlaylists[].files[]])[0]') || { echo "the video is gone" >&2; exit 1; }
  path=$(echo "$file" | jq -re .fileUrl)
  get "${path#https://app.example.com/}" -o "$work/kept"
  [ "$(wc -c <"$work/kept")" = "$(echo "$file" | jq -r .size)" ] || { echo "the video lost its file" >&2; exit 1; }
  ;;
esac
