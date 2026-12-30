#!/bin/sh
# The first setup, then a library with an uploaded comic, its cover and a note on it, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 - "$work/Kept comic.cbz" <<'P'
import struct, sys, zipfile, zlib
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
page = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 200, 300, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + b"\x30\x60\x90" * 200) * 300)) + chunk(b"IEND", b"")
with zipfile.ZipFile(sys.argv[1], "w") as book:
    for name in ("1.png", "2.png"):
        book.writestr(zipfile.ZipInfo(name), page)
P
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
if [ "$1" = seed ]; then
  json auth/setup -H "X-Setup-Token: $(docker exec "$3-bookorbit-1" printenv SETUP_BOOTSTRAP_TOKEN)" \
    --data '{"username": "keeper", "name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
fi
token=$(json auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .accessToken) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  library=$(json libraries --data '{"name": "Kept library", "icon": "book", "folders": ["/books"]}' | jq -re .id)
  book=$(api "libraries/$library/upload" -F "file=@$work/Kept comic.cbz" | jq -re .bookId)
  json "books/$book/personal-note" -X PATCH --data '{"note": "Kept text"}' >/dev/null
  # The cover is taken out of the file afterwards.
  for _ in $(seq 30); do
    api "books/$book/cover" -o /dev/null 2>/dev/null && exit
    sleep 2
  done
  echo "the book never got its cover" >&2
  exit 1
  ;;
verify)
  library=$(json libraries | jq -re '.[] | select(.name == "Kept library") | .id') || { echo "the library is gone" >&2; exit 1; }
  book=$(json "libraries/$library/books" --data '{}' | jq -re '[.. | objects | select(has("title")) | .id][0]') || { echo "the book is gone" >&2; exit 1; }
  json "books/$book/personal-note" | jq -e '.personalNote == "Kept text"' >/dev/null || { echo "the note is gone" >&2; exit 1; }
  api "books/$book/cover" -o /dev/null || { echo "the cover is gone" >&2; exit 1; }
  file=$(json "books/$book" | jq -re '.files[0].id')
  api "books/files/$file/download" | cmp -s - "$work/Kept comic.cbz" || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
