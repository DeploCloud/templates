#!/bin/sh
# It keeps chats and keys in the browser only: this proves that the page and its API answer behind the password.
set -eu
[ "$1" = verify ] || exit 0
url=$2
password=$(docker exec "$3-big-agi-auth-1" printenv ADMIN_PASSWORD)
web() {
  path=$1
  shift
  curl -fsSL -m 60 -u "admin:$password" "$url/$path" "$@"
}
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url")" = 401 ] || { echo "the app is open to anybody" >&2; exit 1; }
for _ in $(seq 30); do
  web "" 2>/dev/null | grep -q "Big-AGI" && break
  sleep 2
done
page=$(web "")
script=$(echo "$page" | grep -o '/_next/static/[^"]*\.js' | head -n 1)
web "${script#/}" | grep -q . || { echo "the page does not load" >&2; exit 1; }
web api/edge/backend.listCapabilities -G --data-urlencode 'batch=1' --data-urlencode 'input={"0":{"json":null}}' | jq -e '.[0].result.data' >/dev/null || { echo "its API does not answer" >&2; exit 1; }
