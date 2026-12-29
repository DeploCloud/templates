#!/bin/sh
# A note and an attachment, sent the way the Joplin apps sync them.
set -eu
password=$(docker exec "$3-joplin-1" printenv DEFAULT_ADMIN_PASSWORD)
url=$2
note=0123456789abcdef0123456789abcdef
file=fedcba9876543210fedcba9876543210
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "X-API-AUTH: ${token:-}" "$url/api/$path" "$@"
}
for _ in 1 2 3 4 5 6 7 8 9 10; do
  token=$(api sessions -H "Content-Type: application/json" --data "{\"email\": \"admin@localhost\", \"password\": \"$password\"}" 2>/dev/null | jq -re .id) && break
  sleep 2
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  printf 'Kept note\n\nKept text\n\nid: %s\nparent_id: \ncreated_time: 2026-01-01T00:00:00.000Z\nupdated_time: 2026-01-01T00:00:00.000Z\nuser_created_time: 2026-01-01T00:00:00.000Z\nuser_updated_time: 2026-01-01T00:00:00.000Z\nencryption_applied: 0\nmarkup_language: 1\nis_shared: 0\ntype_: 1' "$note" |
    api "items/root:/$note.md:/content" -X PUT -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null
  echo "Kept file" | api "items/root:/.resource/$file:/content" -X PUT -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null
  ;;
verify)
  api "items/root:/$note.md:/content" | grep -q "Kept text" || { echo "the note is gone" >&2; exit 1; }
  api "items/root:/.resource/$file:/content" | grep -q "Kept file" || { echo "the attachment is gone" >&2; exit 1; }
  ;;
esac
