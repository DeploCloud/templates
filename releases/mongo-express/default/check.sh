#!/bin/sh
# A database with a collection and a document, through the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-mongo-express-1" printenv ME_CONFIG_BASICAUTH_PASSWORD)
page() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/$path" "$@"
}
case $1 in
seed)
  page "" -o /dev/null -d database=kept
  page db/kept -o /dev/null -d collection=notes
  page db/kept/notes -o /dev/null --data-urlencode 'document={"title": "Kept note", "count": 2026}'
  ;;
verify)
  notes=$(page db/kept/expArr/notes) || { echo "cannot sign in" >&2; exit 1; }
  echo "$notes" | jq -e 'any(.[]; .title == "Kept note" and .count == 2026)' >/dev/null || { echo "the document is gone: $notes" >&2; exit 1; }
  ;;
esac
