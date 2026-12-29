#!/bin/sh
# A finished download and the cookies it signs in to sites with, through the app's own API.
# It refuses private addresses, so the video comes from GitHub.
set -eu
url=$2
password=$(docker exec "$3-metube-auth-1" printenv ADMIN_PASSWORD)
video=https://raw.githubusercontent.com/mdn/learning-area/21973263ba859ff3477919087b488157f9d618a6/html/multimedia-and-embedding/video-and-audio-content/rabbit320.mp4
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/$path" "$@"
}
kept() { api history | jq -re --arg video "$video" '.done[] | select(.url == $video and .status == "finished") | .filename'; }
case $1 in
seed)
  api add -H "Content-Type: application/json" --data "{\"url\": \"$video\", \"download_type\": \"video\", \"codec\": \"auto\", \"format\": \"any\", \"quality\": \"best\"}" |
    jq -e '.status == "ok"' >/dev/null || { echo "it refuses the video" >&2; exit 1; }
  for _ in $(seq 60); do
    ! kept >/dev/null || break
    sleep 2
  done
  printf '# Netscape HTTP Cookie File\n.kept.example.com\tTRUE\t/\tTRUE\t4102444800\tkept\tkept-secret\n' | api upload-cookies -F "cookies=@-;filename=cookies.txt" >/dev/null
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "it does not ask for the password" >&2; exit 1; }
  file=$(kept) || { echo "the download is gone: $(api history)" >&2; exit 1; }
  # What an MP4 file starts with.
  api "download/$(jq -rn --arg file "$file" '$file | @uri')" | head -c 12 | grep -aq ftyp || { echo "its file is gone" >&2; exit 1; }
  api cookie-status | jq -e .has_cookies >/dev/null || { echo "the cookies are gone" >&2; exit 1; }
  ;;
esac
