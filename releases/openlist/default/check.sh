#!/bin/sh
# A storage with an uploaded file, and a user who reads it, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-openlist-1" printenv OPENLIST_ADMIN_PASSWORD)
# It answers errors with a 200 and their code inside.
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@" |
    jq -ce 'if .code == 200 then .data // true else error("\(.code): \(.message)") end'
}
login() { token=$(api auth/login --data "{\"username\": \"$1\", \"password\": \"$2\"}" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  login admin "$password"
  docker exec "$3-openlist-1" mkdir -p /opt/openlist/data/kept
  api admin/storage/create --data '{"mount_path": "/kept", "driver": "Local", "remark": "Kept storage",
    "addition": "{\"root_folder_path\": \"/opt/openlist/data/kept\", \"thumbnail\": false, \"show_hidden\": true, \"mkdir_perm\": \"777\"}"}' >/dev/null
  printf 'Kept file' | api fs/put -X PUT -H "File-Path: /kept/kept.txt" -H "Content-Type: text/plain" --data-binary @- >/dev/null
  api admin/user/create --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "base_path": "/", "role": 0, "permission": 0}' >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026
  # Its storages open a moment after the start.
  for _ in $(seq 20); do
    link=$(api fs/get --data '{"path": "/kept/kept.txt"}' 2>/dev/null | jq -re .raw_url) && break
    sleep 1
  done
  [ -n "${link:-}" ] || { echo "the file is not listed" >&2; exit 1; }
  [ "$(curl -fsSL -m 30 "$url/${link#*://*/}")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
