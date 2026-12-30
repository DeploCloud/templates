#!/bin/sh
# The first account, a library with an uploaded book, its cover, a bookmark and a rating, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(json auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .accessToken) || { echo "cannot log in" >&2; exit 1; }
}
# The same bytes every time.
python3 - "$work/kept.epub" <<'PY'
import struct, sys, zipfile, zlib
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
cover = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 200, 300, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + b"\x28\x78\xc8" * 200) * 300)) + chunk(b"IEND", b"")
files = {
    "mimetype": "application/epub+zip",
    "META-INF/container.xml": '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="kept.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
    "kept.opf": '<?xml version="1.0"?><package version="3.0" unique-identifier="id" xmlns="http://www.idpf.org/2007/opf"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">kept</dc:identifier><dc:title>Kept book</dc:title><dc:creator>Keeper</dc:creator><dc:language>en</dc:language><meta name="cover" content="cover"/></metadata><manifest><item id="cover" href="cover.png" media-type="image/png" properties="cover-image"/><item id="text" href="kept.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="text"/></spine></package>',
    "kept.xhtml": '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>Kept book</title></head><body><p>Kept text</p></body></html>',
    "cover.png": cover,
}
with zipfile.ZipFile(sys.argv[1], "w") as book:
    for name, data in files.items():
        book.writestr(zipfile.ZipInfo(name), data)
PY
book() { api "libraries/$1/book" | jq -ce '.[] | select((.metadata.title // .title) == "Kept book")'; }
case $1 in
seed)
  json setup --data '{"username": "keeper", "email": "keeper@example.com", "name": "Keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  library=$(json libraries --data '{"name": "Kept library", "icon": "book", "iconType": "LUCIDE", "paths": [{"path": "/books"}], "watch": true, "organizationMode": "BOOK_PER_FILE"}')
  id=$(echo "$library" | jq -re .id)
  api files/upload -F "file=@$work/kept.epub;type=application/epub+zip" -F "libraryId=$id" -F "pathId=$(echo "$library" | jq -re '.paths[0].id')"
  for _ in $(seq 40); do
    ! book "$id" >"$work/book" || break
    sleep 2
  done
  book=$(jq -re .id "$work/book") || { echo "the book never shows up: $(api "libraries/$id/book")" >&2; exit 1; }
  json bookmarks --data "{\"bookId\": $book, \"cfi\": \"epubcfi(/6/2!/4/2)\", \"title\": \"Kept bookmark\"}" >/dev/null
  json books/personal-rating -X PUT --data "{\"ids\": [$book], \"rating\": 9}" >/dev/null
  ;;
verify)
  login
  id=$(api libraries | jq -re '.[] | select(.name == "Kept library") | .id') || { echo "the library is gone" >&2; exit 1; }
  item=$(book "$id") || { echo "the book is gone" >&2; exit 1; }
  book=$(echo "$item" | jq -re .id)
  api "books/$book/download" | cmp -s - "$work/kept.epub" || { echo "the book lost its file" >&2; exit 1; }
  type=$(api "media/book/$book/cover" -o /dev/null -w '%{content_type}') || { echo "its cover is gone" >&2; exit 1; }
  case $type in image/*) ;; *) echo "its cover is not a picture: $type" >&2; exit 1 ;; esac
  api "bookmarks/book/$book" | jq -e 'any(.[]; .title == "Kept bookmark")' >/dev/null || { echo "the bookmark is gone" >&2; exit 1; }
  api "books/$book" | jq -e '.personalRating == 9' >/dev/null || { echo "the rating is gone" >&2; exit 1; }
  ;;
esac
