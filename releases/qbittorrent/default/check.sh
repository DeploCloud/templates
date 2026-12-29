#!/bin/sh
# A download it shares, with its category, through the app's own API.
set -eu
password=$(docker exec "$3-qbittorrent-1" printenv WEBUI_PASSWORD)
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Host: 127.0.0.1:8080" "$url/api/v2/$path" "$@"
}
kept() { api "torrents/info?category=Kept" | jq -re '.[] | select(.name == "kept.txt") | .hash'; }
shared() { api "torrents/info?category=Kept" | jq -e '.[] | select(.name == "kept.txt" and .progress == 1 and (.state | test("^(checking|queuedUP|stalledUP|uploading|forcedUP)")))' >/dev/null; }
api auth/login -d username=admin --data-urlencode "password=$password" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  # What a finished download leaves.
  docker exec -u abc "$3-qbittorrent-1" sh -c 'printf "Kept file" >/downloads/kept.txt'
  api torrents/createCategory -d category=Kept -d savePath=/downloads
  task=$(api torrentcreator/addTask --data-urlencode sourcePath=/downloads/kept.txt -d startSeeding=true | jq -re .taskID)
  for _ in $(seq 30); do
    [ "$(api "torrentcreator/status?taskID=$task" | jq -r '.[0].status')" != Finished ] || break
    sleep 1
  done
  hash=$(api torrents/info | jq -re '.[] | select(.name == "kept.txt") | .hash')
  api torrents/setCategory -d "hashes=$hash" -d category=Kept
  ;;
verify)
  hash=$(kept) || { echo "the torrent is gone" >&2; exit 1; }
  # It reads the file again and compares it with the torrent.
  api torrents/recheck -d "hashes=$hash"
  sleep 3
  for _ in $(seq 30); do
    ! shared || exit 0
    sleep 1
  done
  echo "its file is gone: $(api torrents/info)" >&2
  exit 1
  ;;
esac
