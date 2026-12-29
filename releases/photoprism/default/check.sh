#!/bin/sh
# A photo uploaded to an album, with a title and marked as a favorite, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-photoprism-1" printenv PHOTOPRISM_ADMIN_PASSWORD)
photo=$(mktemp)
trap 'rm -f "$photo"' EXIT
python3 -c 'import struct, sys, zlib
def part(kind, data): return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
rows = b"".join(b"\0" + bytes(v for x in range(640) for v in (x % 256, y % 256, 90)) for y in range(480))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 640, 480, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(rows)) + part(b"IEND", b""))' "$photo"
api() {
  path=$1
  shift
  curl -fsS -m 120 -H "X-Auth-Token: ${token:-}" "$url/api/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
session=$(jq -n --arg password "$password" '{username: "admin", $password}' | json session --data @-) || { echo "cannot log in" >&2; exit 1; }
token=$(echo "$session" | jq -re '.access_token // .session_id // .id')
album() { api "albums?count=10&type=album&q=Kept" | jq -re '.[] | select(.Title == "Kept album") | .UID'; }
case $1 in
seed)
  user=$(echo "$session" | jq -re .user.UID)
  api "users/$user/upload/kept" -F "files=@$photo;type=image/png;filename=kept.png" >/dev/null
  json "users/$user/upload/kept" -X PUT --data '{"albums": ["Kept album"]}' >/dev/null
  id=$(api "photos?count=10&merged=true&s=$(album)" | jq -re '.[0].UID')
  json "photos/$id" -X PUT --data '{"Title": "Kept photo", "TitleSrc": "manual"}' >/dev/null
  api "photos/$id/like" -X POST >/dev/null
  ;;
verify)
  id=$(album) || { echo "the album is gone" >&2; exit 1; }
  id=$(api "photos?count=10&merged=true&s=$id" | jq -re '.[] | select(.Title == "Kept photo" and .Favorite) | .UID') || { echo "the photo is gone from the album" >&2; exit 1; }
  hash=$(api "photos/$id" | jq -re '.Files[] | select(.Root == "/" and .FileType == "png") | .Hash') || { echo "the photo has no file" >&2; exit 1; }
  api "dl/$hash?t=$(echo "$session" | jq -re .config.downloadToken)" | cmp -s - "$photo" || { echo "the original is gone" >&2; exit 1; }
  ;;
esac
