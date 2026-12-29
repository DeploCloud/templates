#!/bin/sh
# A folder made and a file uploaded in the browser's page.
set -eu
url=$2
password=$(docker exec "$3-miniserve-1" printenv ADMIN_PASSWORD)
web() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/$path" "$@"
}
case $1 in
seed)
  web "upload?path=/" -o /dev/null -F "mkdir=Kept folder"
  printf 'Kept file' | web "upload?path=/Kept%20folder" -o /dev/null -F "file_to_upload=@-;filename=kept.txt"
  ;;
verify)
  [ "$(web Kept%20folder/kept.txt)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  [ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/Kept%20folder/kept.txt")" = 401 ] || { echo "the file opens without the password" >&2; exit 1; }
  ;;
esac
