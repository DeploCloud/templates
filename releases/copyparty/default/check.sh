#!/bin/sh
# A file in a folder, and its entry in the list of recent uploads, which only the app's own index holds.
set -eu
url=$2
password=$(docker exec "$3-copyparty-1" printenv COPYPARTY_ADMIN_PASSWORD)
web() {
  path=$1
  shift
  curl -fsS -m 30 -H "PW: $password" "$url/$path" "$@"
}
recent() { web "?ru&j" | jq -e 'any(.ups[]; .vp == "/kept/kept.txt" and .un == "admin")' >/dev/null; }
case $1 in
seed)
  web "" -o /dev/null -F act=mkdir -F name=kept
  web kept/kept.txt -o /dev/null -X PUT --data-binary "Kept file"
  # The upload reaches the index a moment later.
  for _ in $(seq 30); do
    recent 2>/dev/null && exit
    sleep 1
  done
  echo "the upload is not in the index" >&2
  exit 1
  ;;
verify)
  [ "$(web kept/kept.txt)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  recent || { echo "the index lost the upload" >&2; exit 1; }
  ;;
esac
