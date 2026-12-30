#!/bin/sh
# The first site and account, an API token and a counted visit, through the setup page and the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url$path" "$@"
}
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Host: app.example.com" -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/api/v0/$path" "$@"
}
hits() { api "stats/hits?start=2026-01-01T00:00:00Z" | jq -e '.hits[] | select(.path == "/kept" and .title == "Kept page" and .count >= 1)' >/dev/null; }
case $1 in
seed)
  web / -o /dev/null -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026 -d vhost=app.example.com
  page=$(web /user/api)
  csrf=$(echo "$page" | sed -n 's/.*name="csrf" value="\([^"]*\)".*/\1/p' | head -n 1)
  web /user/api-token -o /dev/null -d "csrf=$csrf" -d "name=Kept token" -d 'permissions[]=1' -d 'permissions[]=2' -d 'permissions[]=64' -d 'sites[]=-1'
  ;;
verify)
  web /user/requestlogin -o /dev/null -d email=keeper@example.com -d password=Kept-by-Deplo-2026
  ;;
esac
page=$(web /user/api) || { echo "cannot log in" >&2; exit 1; }
token=$(echo "$page" | tr '\n' ' ' | sed -n 's/.*Kept token[^"]*.*data-show="\([^"]*\)".*/\1/p')
[ -n "$token" ] || { echo "the API token is gone" >&2; echo "$page" | grep -n -A20 "Kept token" >&2; exit 1; }
if [ "$1" = seed ]; then
  api count --data '{"no_sessions": true, "hits": [{"path": "/kept", "title": "Kept page"}]}' >/dev/null
  # Visits are written to the database every few seconds.
  for _ in $(seq 20); do
    hits && exit
    sleep 2
  done
fi
hits || { echo "the counted visit is gone" >&2; exit 1; }
