#!/bin/sh
# A user of their own, an uploaded file, a link to it with a password, and an API token that has to keep working.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" "$url/api/$path" "$@"
}
login() {
  curl -fsS -m 30 -X POST -H "X-Password: $2" "$url/api/auth/login?username=$1" || { echo "$1 cannot log in" >&2; exit 1; }
}
shared() { curl -sS -m 30 -H "X-SHARE-PASSWORD: $1" "$url/public/api/resources/download?hash=$share&file=/"; }
case $1 in
seed)
  password=$(docker exec "$3-filebrowser-quantum-1" printenv FILEBROWSER_ADMIN_PASSWORD)
  token=$(login admin "$password")
  api users -H "X-Password: $password" -H "Content-Type: application/json" --data '{"which": [], "data": {"username": "keeper", "password": "Kept-by-Deplo-2026",
    "loginMethod": "password", "permissions": {"api": true, "admin": false, "share": true, "realtime": false},
    "scopes": [{"name": "srv", "scope": "/", "permissions": {"view": true, "download": true, "modify": true, "create": true, "delete": true}}]}}' >/dev/null
  token=$(login keeper Kept-by-Deplo-2026)
  api "resources?source=srv&path=/kept.txt" --data-binary "Kept file" >/dev/null
  api share -H "Content-Type: application/json" --data '{"source": "srv", "path": "/kept.txt", "password": "Kept-by-Deplo-2026", "title": "Kept share"}' >/dev/null
  api "auth/token?name=kept&days=365&permissions=api,share" -X POST >/dev/null
  ;;
verify)
  token=$(login keeper Kept-by-Deplo-2026)
  token=$(api "auth/token?name=kept" | jq -re .token) || { echo "the API token is gone" >&2; exit 1; }
  [ "$(api "resources/download?source=srv&file=/kept.txt")" = "Kept file" ] || { echo "the file is gone, or the API token is refused" >&2; exit 1; }
  share=$(api share/list | jq -re '.[] | select(.title == "Kept share") | .hash') || { echo "the link is gone" >&2; exit 1; }
  [ "$(shared Kept-by-Deplo-2026)" = "Kept file" ] || { echo "the link does not open with its password: $(shared Kept-by-Deplo-2026)" >&2; exit 1; }
  [ "$(shared another)" != "Kept file" ] || { echo "the link asks for no password" >&2; exit 1; }
  ;;
esac
