#!/bin/sh
# A tracker with its key, and the key of the film database, through the API of the app's own page.
set -eu
url=$2
password=$(docker exec "$3-jackett-1" printenv JACKETT_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/v2.0/$path" "$@"
}
curl -fsS -m 60 -b "$jar" -c "$jar" -o /dev/null --data-urlencode "password=$password" "$url/UI/Dashboard"
api server/config | jq -e .app_version >/dev/null 2>&1 || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api server/config | jq '.omdbkey = "kept-film-key" | .omdburl = ""' | api server/config --data-binary @- >/dev/null
  # Changed settings can start its page again.
  for _ in $(seq 30); do
    api server/config >/dev/null 2>&1 && break
    sleep 1
  done
  api indexers/milkie/config | jq '[.[] | if .id == "apikey" then .value = "kept-tracker-key" else . end | {id, value, values}]' | api indexers/milkie/config --data-binary @- >/dev/null
  ;;
verify)
  api server/config | jq -e '.omdbkey == "kept-film-key"' >/dev/null || { echo "the film database's key is gone" >&2; exit 1; }
  api "indexers?configured=true" | jq -e 'any(.[]; .id == "milkie")' >/dev/null || { echo "the tracker is gone" >&2; exit 1; }
  api indexers/milkie/config | jq -e 'any(.[]; .id == "apikey" and .value == "kept-tracker-key")' >/dev/null || { echo "the tracker lost its key" >&2; exit 1; }
  ;;
esac
