#!/bin/sh
# An account that alone may see and upload files, and a file it uploaded.
set -eu
password=$(docker exec "$3-hfs-1" printenv HFS_INITIAL_ADMIN_PASSWORD)
url=$2
admin() {
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/~/api/$1" --data "$2"
}
case $1 in
seed)
  admin add_account '{"username": "keeper", "password": "Kept-by-Deplo-2026", "notes": "Kept account"}' >/dev/null
  admin set_vfs '{"uri": "/", "props": {"can_see": ["keeper"], "can_read": ["keeper"], "can_list": ["keeper"], "can_upload": ["keeper"]}}' >/dev/null
  printf 'Kept file' | curl -fsS -m 30 -o /dev/null -u keeper:Kept-by-Deplo-2026 "$url/kept.txt" -X PUT --data-binary @-
  ;;
verify)
  admin get_account '{"username": "keeper"}' | jq -e '.notes == "Kept account"' >/dev/null || { echo "the account is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -u keeper:Kept-by-Deplo-2026 "$url/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/kept.txt")" = 401 ] || { echo "the file is open to everybody now" >&2; exit 1; }
  ;;
esac
