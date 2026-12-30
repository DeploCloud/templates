#!/bin/sh
# A picture with a comment in a playlist, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-mediacms-1" printenv ADMIN_PASSWORD)
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
api() { path=$1; shift; curl -fsS -m 60 -u "admin:$password" "$url/api/v1/$path" "$@"; }
api whoami >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  echo $png | base64 -d >"$file"
  media=$(api media -F "title=Kept picture" -F "description=Kept words" -F "media_file=@$file;filename=kept.png;type=image/png" | jq -re .friendly_token)
  for _ in $(seq 60); do
    [ "$(api "media/$media" | jq -r .encoding_status)" = success ] && break
    sleep 2
  done
  [ "$(api "media/$media" | jq -r .encoding_status)" = success ] || { echo "the picture is never ready" >&2; exit 1; }
  api "media/$media/comments" -F "text=Kept comment" >/dev/null
  playlist=$(api playlists -F "title=Kept playlist" -F "description=Kept" | jq -re .api_url | sed 's|/*$||; s|.*/||')
  api "playlists/$playlist" -X PUT -F "type=add" -F "media_friendly_token=$media" >/dev/null
  ;;
verify)
  playlist=$(api "playlists?author=admin" | jq -re '.results[] | select(.title == "Kept playlist") | .api_url' | sed 's|/*$||; s|.*/||') && [ -n "$playlist" ] ||
    { echo "the playlist is gone" >&2; exit 1; }
  media=$(api "playlists/$playlist" | jq -re '.playlist_media[] | select(.title == "Kept picture") | .friendly_token') || { echo "the picture left the playlist" >&2; exit 1; }
  found=$(api "media/$media")
  echo "$found" | jq -e '.description == "Kept words"' >/dev/null || { echo "its words are gone" >&2; exit 1; }
  api "media/$media/comments" | jq -e 'any(.results[]; .text == "Kept comment")' >/dev/null || { echo "its comment is gone" >&2; exit 1; }
  path=$(echo "$found" | jq -re .original_media_url | sed 's|^https*://[^/]*||')
  [ "$(curl -fsS -m 60 -u "admin:$password" "$url$path" | base64 -w 0)" = "$png" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
