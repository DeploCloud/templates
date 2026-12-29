#!/bin/sh
# The server password, a budget uploaded by a device, a change synced after it and a bank key, through the app's own API.
set -eu
url=$2
id=2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Actual-Token: ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() { token=$(json account/login --data '{"password": "Kept-by-Deplo-2026"}' | jq -re .data.token) || { echo "cannot log in" >&2; exit 1; }; }
group() { api sync/list-user-files | jq -re --arg id "$id" '.data[] | select(.fileId == $id and .name == "Kept budget") | .groupId'; }
# What a device sends: its new changes, and the time of the last one it has.
sync() {
  python3 - "$id" "$group" "$1" >"$work/request" <<'PY'
import sys
def field(number, data):
    data = data if isinstance(data, bytes) else data.encode()
    size, length = b"", len(data)
    while length > 127:
        size, length = size + bytes([length % 128 + 128]), length // 128
    return bytes([number * 8 + 2]) + size + bytes([length]) + data
file, group, text = sys.argv[1:]
change = field(1, "notes") + field(2, "kept") + field(3, "note") + field(4, "S:" + text)
message = field(1, field(1, "2026-01-01T00:00:00.000Z-0000-a1b2c3d4e5f60718") + field(3, change)) if text else b""
sys.stdout.buffer.write(message + field(2, file) + field(3, group) + field(6, "1970-01-01T00:00:00.000Z-0000-0000000000000000"))
PY
  api sync/sync -H "Content-Type: application/actual-sync" --data-binary "@$work/request" -o "$work/answer"
}
case $1 in
seed)
  json account/bootstrap --data '{"password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  python3 - "$work" "$id" <<'PY'
import json, sqlite3, sys, zipfile
work, budget = sys.argv[1:]
db = sqlite3.connect(work + "/db.sqlite")
db.execute("CREATE TABLE notes (id TEXT PRIMARY KEY, note TEXT)")
db.execute("INSERT INTO notes VALUES ('budget', 'Kept text')")
db.commit()
with zipfile.ZipFile(work + "/kept.zip", "w") as out:
    out.write(work + "/db.sqlite", "db.sqlite")
    out.writestr("metadata.json", json.dumps({"id": "Kept-budget", "budgetName": "Kept budget", "cloudFileId": budget}))
PY
  api sync/upload-user-file -H "Content-Type: application/encrypted-file" -H "X-Actual-File-Id: $id" -H "X-Actual-Name: Kept%20budget" -H "X-Actual-Format: 2" \
    --data-binary "@$work/kept.zip" >/dev/null
  group=$(group)
  sync "Kept change"
  json secret --data '{"name": "simplefin_token", "value": "kept-secret"}' >/dev/null
  ;;
verify)
  login
  group=$(group) || { echo "the budget is gone" >&2; exit 1; }
  api sync/download-user-file -H "X-Actual-File-Id: $id" -o "$work/kept.zip"
  python3 -m zipfile -e "$work/kept.zip" "$work"
  python3 -c 'import sqlite3, sys; sys.exit(sqlite3.connect(sys.argv[1]).execute("SELECT note FROM notes").fetchone() != ("Kept text",))' "$work/db.sqlite" || { echo "the budget lost its content" >&2; exit 1; }
  sync ""
  grep -aq "Kept change" "$work/answer" || { echo "the synced change is gone" >&2; exit 1; }
  api secret/simplefin_token || { echo "the bank key is gone" >&2; exit 1; }
  ;;
esac
