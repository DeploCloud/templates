#!/bin/sh
# A storage in the app's own folder with an uploaded file, and an account that reads it, through the app's own API.
set -eu
url=$2
# It answers 200 to everything: the real code is in the text.
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: ${token:-}" "$url/api/$path" "$@" | jq -e 'if .code == 200 then . else (.message | halt_error) end'
}
login() {
  token=$(api auth/login -H "$json" --data "{\"username\": \"$1\", \"password\": \"$2\"}" | jq -re .data.token) || { echo "cannot log in as $1" >&2; exit 1; }
}
json="Content-Type: application/json"
case $1 in
seed)
  login admin "$(docker exec "$3-alist-1" printenv ALIST_ADMIN_PASSWORD)"
  api admin/storage/create -H "$json" --data '{
    "mount_path": "/kept", "driver": "Local", "order": 0, "remark": "", "cache_expiration": 30, "web_proxy": false, "webdav_policy": "native_proxy",
    "addition": "{\"root_folder_path\": \"/opt/alist/files\", \"thumbnail\": false, \"show_hidden\": true, \"mkdir_perm\": \"777\", \"recycle_bin_path\": \"delete permanently\"}"
  }' >/dev/null
  api fs/put -X PUT -H "File-Path: %2Fkept%2Fkept.txt" -H "Content-Type: text/plain" --data-binary "Kept file" >/dev/null
  api admin/role/create -H "$json" --data '{"name": "Kept role", "permission_scopes": [{"path": "/kept", "permission": 0}]}' >/dev/null
  role=$(api admin/role/list | jq -re '.data.content[] | select(.name == "Kept role") | .id')
  api admin/user/create -H "$json" --data "{\"username\": \"keeper\", \"password\": \"Kept-by-Deplo-2026\", \"base_path\": \"/\", \"role\": [$role]}" >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026
  sign=$(api fs/get -H "$json" --data '{"path": "/kept/kept.txt", "password": ""}' | jq -re '.data | select(.size == 9) | .sign') || { echo "the file is gone" >&2; exit 1; }
  [ "$(curl -fsSL -m 30 "$url/d/kept/kept.txt?sign=$sign")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
