#!/bin/sh
# The first account, a comic uploaded through /files and scanned into a library, a page marked in it and how far it was read.
set -eu
url=$2
page=$(mktemp)
trap 'rm -f "$page"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
comic() {
  python3 -c '
import io, struct, sys, zipfile, zlib
def png(shade):
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes([shade]) * 64 for _ in range(96))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 64, 96, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")
pages = [png(shade) for shade in (40, 120, 200)]
if sys.argv[1] == "page":
    sys.stdout.buffer.write(pages[1])
else:
    file = io.BytesIO()
    with zipfile.ZipFile(file, "w") as comic:
        for number, data in enumerate(pages, 1):
            comic.writestr(f"{number:03}.png", data)
    sys.stdout.buffer.write(file.getvalue())' "$1"
}
login() {
  user=$(api Account/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in" >&2; exit 1; }
  token=$(echo "$user" | jq -re .token)
  key=$(echo "$user" | jq -re .apiKey)
}
series() { api "Series/all-v2" --data '{"statements": [], "combination": 1, "limitTo": 0}' | jq -re '.[] | select(.name == "Kept comic") | .id'; }
case $1 in
seed)
  api Account/register --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  password=$(docker exec "$3-files-1" printenv FILES_PASSWORD)
  docker exec "$3-kavita-1" curl -fsS -m 30 -o /dev/null -H "PW: $password" -X MKCOL "http://files:3923/files/Kept%20comic/"
  comic file | docker exec -i "$3-kavita-1" curl -fsS -m 30 -o /dev/null -H "PW: $password" -T - "http://files:3923/files/Kept%20comic/Kept%20comic%20v01.cbz"
  api Library/create --data '{"id": 0, "name": "Kept library", "type": 0, "folders": ["/books"], "includeInDashboard": true, "includeInSearch": true, "manageCollections": true,
    "manageReadingLists": true, "allowScrobbling": false, "allowMetadataMatching": false, "enableMetadata": true, "removePrefixForSortName": false,
    "inheritWebLinksFromFirstChapter": false, "metadataProvider": 3, "fileGroupTypes": [1, 2, 3, 4], "excludePatterns": []}' >/dev/null
  for _ in $(seq 60); do
    series=$(series) && break
    sleep 2
  done
  [ -n "$series" ] || { echo "the comic is not found" >&2; exit 1; }
  chapter=$(api "Series/volumes?seriesId=$series" | jq -re '.[0].chapters[0]')
  library=$(api Library/libraries | jq -re '.[] | select(.name == "Kept library") | .id')
  place=$(echo "$chapter" | jq -c --argjson series "$series" --argjson library "$library" '{volumeId, chapterId: .id, seriesId: $series, libraryId: $library}')
  api Reader/progress --data "$(echo "$place" | jq -c '. + {pageNum: 2}')" >/dev/null
  api Reader/bookmark --data "$(echo "$place" | jq -c 'del(.libraryId) + {page: 1}')" >/dev/null
  ;;
verify)
  login
  series=$(series) || { echo "the comic is gone" >&2; exit 1; }
  chapter=$(api "Series/volumes?seriesId=$series" | jq -re '.[0].chapters[0].id')
  comic page >"$page"
  api "Reader/image?chapterId=$chapter&page=1&apiKey=$key" | cmp -s - "$page" || { echo "the comic does not open" >&2; exit 1; }
  api "Reader/get-progress?chapterId=$chapter" | jq -e '.pageNum == 2' >/dev/null || { echo "the reading progress is gone" >&2; exit 1; }
  api "Reader/chapter-bookmarks?chapterId=$chapter" | jq -e '.[] | select(.page == 1)' >/dev/null || { echo "the bookmark is gone" >&2; exit 1; }
  api "Reader/bookmark-image?seriesId=$series&page=0&apiKey=$key" | cmp -s - "$page" || { echo "the bookmarked page is gone" >&2; exit 1; }
  ;;
esac
