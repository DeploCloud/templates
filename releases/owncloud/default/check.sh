#!/bin/sh
# A second user with a file, its older version, and the link that shares it behind a password, through the app's own API.
set -eu
url=$2
host="Host: app.example.com"
admin=$(docker exec "$3-owncloud-1" printenv OWNCLOUD_ADMIN_USERNAME):$(docker exec "$3-owncloud-1" printenv OWNCLOUD_ADMIN_PASSWORD)
keeper=keeper:Kept-by-Deplo-2026
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "$host" -H "OCS-APIRequest: true" "$url/$path" "$@"
}
file=remote.php/dav/files/keeper/Kept%20folder/kept.txt
case $1 in
seed)
  api "ocs/v2.php/cloud/users?format=json" -u "$admin" -d userid=keeper -d password=Kept-by-Deplo-2026 | jq -e '.ocs.meta.status == "ok"' >/dev/null
  api remote.php/dav/files/keeper/Kept%20folder -u "$keeper" -X MKCOL
  printf 'Kept version' | api "$file" -u "$keeper" -T - -H "X-OC-MTime: 1767323045" -o /dev/null
  sleep 2
  printf 'Kept file' | api "$file" -u "$keeper" -T - -o /dev/null
  api "ocs/v2.php/apps/files_sharing/api/v1/shares?format=json" -u "$keeper" --data-urlencode "path=/Kept folder/kept.txt" -d shareType=3 -d name=Kept -d password=Kept-by-Deplo-2026 |
    jq -e '.ocs.meta.status == "ok"' >/dev/null
  ;;
verify)
  [ "$(api "$file" -u "$keeper")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  id=$(api "$file" -u "$keeper" -X PROPFIND -H "Depth: 0" --data '<d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns"><d:prop><oc:fileid/></d:prop></d:propfind>' | sed -n 's|.*<oc:fileid>\([0-9]*\)</oc:fileid>.*|\1|p')
  version=$(api "remote.php/dav/meta/$id/v" -u "$keeper" -X PROPFIND -H "Depth: 1" | grep -o "/remote.php/dav/meta/$id/v/[0-9][^<]*" | head -n 1)
  [ -n "$version" ] && [ "$(api "${version#/}" -u "$keeper")" = "Kept version" ] || { echo "its older version is gone" >&2; exit 1; }
  link=$(api "ocs/v2.php/apps/files_sharing/api/v1/shares?format=json" -u "$keeper" | jq -re '.ocs.data[] | select(.name == "Kept") | .token') || { echo "the link is gone" >&2; exit 1; }
  [ "$(api "remote.php/dav/public-files/$link/kept.txt" -u "public:Kept-by-Deplo-2026")" = "Kept file" ] || { echo "the link does not open" >&2; exit 1; }
  ! api "remote.php/dav/public-files/$link/kept.txt" -u public:wrong >/dev/null 2>&1 || { echo "the link lost its password" >&2; exit 1; }
  ;;
esac
