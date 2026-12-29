#!/bin/sh
# Three minutes of history of the watched site, here the app itself. It checks once a minute, so a history that
# starts again has one result when this looks at it.
set -eu
[ "$1" != inputs ] || { echo "SITE_URL=http://localhost:8080/health"; exit; }
url=$2
kept() { curl -fsS -m 30 "$url/api/v1/endpoints/_website/statuses?pageSize=50" | jq -e '[.results[] | select(.success)] | length >= 3' >/dev/null; }
case $1 in
seed)
  for _ in $(seq 40); do
    ! kept || exit 0
    sleep 5
  done
  echo "it does not watch the site" >&2
  exit 1
  ;;
verify)
  kept || { echo "the history is gone" >&2; exit 1; }
  ;;
esac
