#!/bin/sh
# The first account, an uploaded audiobook with its cover, bookmark and progress, and a podcast, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 - "$work" <<'PY'
import struct, sys, wave, zlib
with wave.open(sys.argv[1] + "/kept.wav", "wb") as song:
    song.setparams((1, 2, 8000, 0, "NONE", ""))
    song.writeframes(bytes(160000))
part = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
with open(sys.argv[1] + "/kept.png", "wb") as cover:
    cover.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 16, 16, 8, 2, 0, 0, 0)))
    cover.write(part(b"IDAT", zlib.compress((b"\0" + b"\x2a\x64\x96" * 16) * 16)) + part(b"IEND", b""))
PY
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(json login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .user.accessToken) || { echo "cannot log in" >&2; exit 1; }
}
library() { api api/libraries | jq -re --arg name "$1" '.libraries[] | select(.name == $name) | .id'; }
item() { api "api/libraries/$1/items" | jq -re --arg title "$2" '.results[] | select(.media.metadata.title == $title) | .id'; }
audio() { api "api/items/$1?expanded=1" | jq -re '(.media.audioFiles // [.media.episodes[].audioFile])[0].ino'; }
add() {
  made=$(json api/libraries --data "{\"name\": \"$1\", \"mediaType\": \"$2\", \"folders\": [{\"fullPath\": \"/$3\"}]}")
  id=$(echo "$made" | jq -re .id)
  api api/upload -o /dev/null -F "title=$4" -F "author=Kept author" -F "library=$id" -F "folder=$(echo "$made" | jq -re '.folders[0].id')" -F "0=@$work/kept.wav;type=audio/wav"
  api "api/libraries/$id/scan" -o /dev/null -X POST
  for _ in $(seq 30); do
    item "$id" "$4" 2>/dev/null && return
    sleep 2
  done
  echo "$4 is not in the library" >&2
  return 1
}
case $1 in
seed)
  json init -o /dev/null --data '{"newRoot": {"username": "keeper", "password": "Kept-by-Deplo-2026"}}'
  login
  add "Kept podcasts" podcast podcasts "Kept podcast" >/dev/null
  book=$(add "Kept books" book audiobooks "Kept book")
  api "api/items/$book/cover" -o /dev/null -F "cover=@$work/kept.png;type=image/png"
  json "api/me/item/$book/bookmark" -o /dev/null --data '{"time": 4, "title": "Kept bookmark"}'
  json "api/me/progress/$book" -o /dev/null -X PATCH --data '{"currentTime": 5, "duration": 10, "progress": 0.5}'
  ;;
verify)
  login
  book=$(item "$(library "Kept books")" "Kept book") || { echo "the audiobook is gone" >&2; exit 1; }
  podcast=$(item "$(library "Kept podcasts")" "Kept podcast") || { echo "the podcast is gone" >&2; exit 1; }
  for id in $book $podcast; do
    api "api/items/$id/file/$(audio "$id")" | cmp -s - "$work/kept.wav" || { echo "the file of $id does not play" >&2; exit 1; }
  done
  api "api/items/$book/cover?raw=1" | cmp -s - "$work/kept.png" || { echo "the cover is gone" >&2; exit 1; }
  api api/me | jq -e --arg id "$book" 'any(.bookmarks[]; .libraryItemId == $id and .title == "Kept bookmark") and any(.mediaProgress[]; .libraryItemId == $id and .currentTime == 5)' >/dev/null ||
    { echo "the bookmark or the progress is gone" >&2; exit 1; }
  ;;
esac
