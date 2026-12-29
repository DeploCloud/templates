#!/bin/sh
# A card with a picture, synced the way the Anki apps do it.
set -eu
url=$2
box=$3-anki-sync-server-1
login=$(docker exec "$box" printenv SYNC_USER1)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ask() {
  path=$1
  shift
  curl -fsS -m 60 -F c=0 --form-string "k=${key:-}" --form-string s=kept "$url/$path" "$@"
}
collection() { ask sync/download -F "data={}" -o "$work/collection.anki2"; }
key=$(jq -n --arg login "$login" '($login | index(":")) as $at | {u: $login[:$at], p: $login[$at + 1:]}' >"$work/login" && ask sync/hostKey -F "data=<$work/login" | jq -re .key) ||
  { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  collection
  python3 - "$work" <<'PY'
import json, sqlite3, sys, zipfile
work = sys.argv[1]
db = sqlite3.connect(work + "/collection.anki2")
model = next(iter(json.loads(db.execute("SELECT models FROM col").fetchone()[0])))
db.execute("INSERT INTO notes VALUES (1767225600000, 'keptnote', ?, 1767225600, 0, ' kept ', ?, 'Kept question', 0, 0, '')", (model, 'Kept question\x1fKept answer<img src="kept.png">'))
db.execute("INSERT INTO cards VALUES (1767225600001, 1767225600000, 1, 0, 1767225600, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, '')")
db.commit()
with zipfile.ZipFile(work + "/media.zip", "w") as out:
    out.writestr("0", "Kept picture")
    out.writestr("_meta", json.dumps([["kept.png", "0"]]))
PY
  [ "$(ask sync/upload -F "data=@$work/collection.anki2")" = OK ] || { echo "it refused the collection" >&2; exit 1; }
  ask msync/uploadChanges -F "data=@$work/media.zip" | jq -e '.err == "" and .data[0] == 1' >/dev/null || { echo "it refused the picture" >&2; exit 1; }
  ;;
verify)
  collection
  python3 -c 'import sqlite3, sys
sys.exit(sqlite3.connect(sys.argv[1]).execute("SELECT count(*) FROM cards JOIN notes ON notes.id = nid WHERE flds LIKE ?", ("Kept question_Kept answer%",)).fetchone() != (1,))' "$work/collection.anki2" ||
    { echo "the card is gone" >&2; exit 1; }
  ask msync/downloadFiles -F 'data={"files": ["kept.png"]}' -o "$work/media.zip" || { echo "its picture is gone" >&2; exit 1; }
  python3 -c 'import sys, zipfile; sys.exit(zipfile.ZipFile(sys.argv[1]).read("0") != b"Kept picture")' "$work/media.zip" || { echo "its picture lost its content" >&2; exit 1; }
  ;;
esac
