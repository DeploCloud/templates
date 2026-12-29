#!/bin/sh
# It keeps nothing, its pages are written in the App's Files: the user signs in and gets the home page.
set -eu
url=$2
password=$(docker exec "$3-glance-1" printenv GLANCE_ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/api/pages/home/content/")" = 401 ] || { echo "anyone can read the page" >&2; exit 1; }
curl -fsS -m 30 -c "$jar" -o /dev/null -H "Content-Type: application/json" "$url/api/authenticate" --data "{\"username\": \"admin\", \"password\": \"$password\"}" || { echo "cannot log in" >&2; exit 1; }
curl -fsS -m 30 -b "$jar" "$url/" | grep -q "<title>Home" || { echo "the page is gone" >&2; exit 1; }
curl -fsS -m 120 -b "$jar" "$url/api/pages/home/content/" | grep -q "widget-type-calendar" || { echo "its widgets are gone" >&2; exit 1; }
