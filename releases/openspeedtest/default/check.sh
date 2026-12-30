#!/bin/sh
# It keeps nothing: the gate refuses who has no password, and lets the user download and upload as a speed test does.
set -eu
[ "$1" != seed ] || exit 0
url=$2
password=$(docker exec "$3-openspeedtest-auth-1" printenv ADMIN_PASSWORD)
page() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/$path" "$@"
}
for _ in $(seq 30); do
  page "" >/dev/null 2>&1 && break
  sleep 1
done
[ "$(curl -s -m 10 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "it opens without a password" >&2; exit 1; }
page "" | grep -q OpenSpeedTest || { echo "the page is not the app's" >&2; exit 1; }
size=$(page downloading -o /dev/null -w '%{size_download}')
[ "$size" -gt 10000000 ] || { echo "the download is $size bytes" >&2; exit 1; }
size=$(head -c 10000000 /dev/zero | page upload -o /dev/null -w '%{size_upload}' --data-binary @-)
[ "$size" = 10000000 ] || { echo "it takes only $size bytes" >&2; exit 1; }
