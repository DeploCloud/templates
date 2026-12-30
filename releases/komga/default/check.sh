#!/bin/sh
# The first account, a comic uploaded through /files and scanned into a library, a reading list and how far it was read.
set -eu
url=$2
files=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-files-1"):3923/files
password=$(docker exec "$3-komga-1" printenv FILES_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 -c '
import struct, sys, zipfile, zlib
def png(shade):
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes([shade]) * 64 for _ in range(96))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 64, 96, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")
pages = [png(shade) for shade in (40, 120, 200)]
open(sys.argv[1] + "/page", "wb").write(pages[1])
with zipfile.ZipFile(sys.argv[1] + "/comic", "w") as comic:
    for number, data in enumerate(pages, 1):
        comic.writestr(zipfile.ZipInfo(f"{number:03}.png"), data)' "$work"
api() {
  path=$1
  shift
  curl -fsS -m 60 -u keeper@example.com:Kept-by-Deplo-2026 "$url/api/$path" "$@"
}
book() { api v1/books/list --json '{}' | jq -ce '.content[] | select(.name == "Kept comic 1" and .media.status == "READY")'; }
case $1 in
seed)
  curl -fsS -m 30 -X POST -o /dev/null -H "X-Komga-Email: keeper@example.com" -H "X-Komga-Password: Kept-by-Deplo-2026" "$url/api/v1/claim"
  curl -fsS -m 30 -o /dev/null -H "PW: $password" "$files/" -F act=mkdir -F name=kept
  curl -fsS -m 30 -o /dev/null -H "PW: $password" -T "$work/comic" "$files/kept/Kept%20comic%201.cbz"
  api v1/libraries --json '{"name": "Kept library", "root": "/data"}' >/dev/null
  for _ in $(seq 60); do
    id=$(book | jq -r .id) && [ -n "$id" ] && break
    sleep 2
  done
  [ -n "$id" ] || { echo "the comic is not found: $(api v1/books/list --json '{}')" >&2; exit 1; }
  api "v1/books/$id/read-progress" -X PATCH --json '{"page": 2, "completed": false}'
  api v1/readlists --json "{\"name\": \"Kept list\", \"bookIds\": [\"$id\"]}" >/dev/null
  ;;
verify)
  api v2/users/me >/dev/null || { echo "cannot log in" >&2; exit 1; }
  book=$(book) || { echo "the comic is gone" >&2; exit 1; }
  id=$(printf '%s' "$book" | jq -r .id)
  printf '%s' "$book" | jq -e '.readProgress.page == 2' >/dev/null || { echo "the reading progress is gone" >&2; exit 1; }
  api v1/readlists | jq -e --arg id "$id" 'any(.content[]; .name == "Kept list" and .bookIds == [$id])' >/dev/null || { echo "the reading list is gone" >&2; exit 1; }
  api "v1/books/$id/pages/2" | cmp -s - "$work/page" || { echo "the comic does not open" >&2; exit 1; }
  curl -fsS -m 30 -H "PW: $password" "$files/kept/Kept%20comic%201.cbz" | cmp -s - "$work/comic" || { echo "the uploaded file is gone" >&2; exit 1; }
  ;;
esac
