#!/bin/sh
# A comic in the library, in a category, with a bookmark and how far it was read, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-suwayomi-1" printenv AUTH_PASSWORD)
page=$(mktemp)
trap 'rm -f "$page"' EXIT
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
web() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url$path" "$@"
}
api() {
  answer=$(web /api/graphql --json "$(jq -nc --arg query "$1" '{query: $query}')")
  printf '%s' "$answer" | jq -ce 'select(.errors == null) | .data' || { echo "$1 answers $answer" >&2; exit 1; }
}
for _ in $(seq 30); do
  web /api/v1/settings/about >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  docker exec "$3-suwayomi-1" mkdir -p "/home/suwayomi/.local/share/Tachidesk/local/Kept comic"
  comic file | docker exec -i "$3-suwayomi-1" sh -c 'cat >"/home/suwayomi/.local/share/Tachidesk/local/Kept comic/Kept chapter 1.cbz"'
  comic=$(api 'mutation { fetchSourceManga(input: {source: "0", type: POPULAR, page: 1}) { mangas { id title } } }' | jq -re '.fetchSourceManga.mangas[] | select(.title == "Kept comic") | .id')
  chapter=$(api "mutation { fetchChapters(input: {mangaId: $comic}) { chapters { id } } }" | jq -re '.fetchChapters.chapters[0].id')
  category=$(api 'mutation { createCategory(input: {name: "Kept category"}) { category { id } } }' | jq -re .createCategory.category.id)
  api "mutation { updateManga(input: {id: $comic, patch: {inLibrary: true}}) { manga { id } } }" >/dev/null
  api "mutation { updateMangaCategories(input: {id: $comic, patch: {addToCategories: [$category]}}) { manga { id } } }" >/dev/null
  api "mutation { fetchChapterPages(input: {chapterId: $chapter}) { pages } }" >/dev/null
  api "mutation { updateChapter(input: {id: $chapter, patch: {isBookmarked: true, lastPageRead: 1}}) { chapter { id } } }" >/dev/null
  # What it changed reaches the disk a moment later.
  sleep 5
  ;;
verify)
  kept=$(api '{ mangas(condition: {title: "Kept comic", inLibrary: true}) { nodes { categories { nodes { name } } chapters { nodes { id isBookmarked lastPageRead } } } } }' | jq -ce '.mangas.nodes[0] // empty') ||
    { echo "the comic is gone from the library" >&2; exit 1; }
  printf '%s' "$kept" | jq -e '.categories.nodes | any(.name == "Kept category")' >/dev/null || { echo "its category is gone" >&2; exit 1; }
  printf '%s' "$kept" | jq -e '.chapters.nodes[0] | .isBookmarked and .lastPageRead == 1' >/dev/null || { echo "the bookmark or the reading progress is gone: $kept" >&2; exit 1; }
  pages=$(api "mutation { fetchChapterPages(input: {chapterId: $(printf '%s' "$kept" | jq '.chapters.nodes[0].id')}) { pages } }")
  comic page >"$page"
  web "$(printf '%s' "$pages" | jq -re '.fetchChapterPages.pages[1]')" | cmp -s - "$page" || { echo "the comic does not open: $pages" >&2; exit 1; }
  ;;
esac
