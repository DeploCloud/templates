#!/bin/sh
# The first account, a filter, and a download app whose key is sent to a stand-in when it is tested.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -sS --fail-with-body -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
login() { api auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' || { echo "cannot log in" >&2; exit 1; }; }
stand_in() {
  docker exec -d "$3-autobrr-1" timeout 60 nc -lk -p 9999 -e sh -c '
    status="401 Unauthorized"
    while read -r line; do
      case $line in *kept-secret*) status="200 OK" ;; ?) break ;; esac
    done
    printf "HTTP/1.1 %s\r\nContent-Type: application/json\r\nContent-Length: 21\r\nConnection: close\r\n\r\n{\"version\":\"4.0.0.1\"}" "$status"'
  sleep 2
}
case $1 in
seed)
  api auth/onboard --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  api filters --data '{"name": "Kept filter", "enabled": true, "priority": 7, "shows": "Kept show", "resolutions": ["2160p"], "codecs": [], "sources": [], "containers": [], "origins": []}' >/dev/null
  api downloaders --data '{"name": "Kept app", "type": "SONARR", "enabled": true, "host": "http://127.0.0.1:9999", "settings": {"apikey": "kept-secret"}}' >/dev/null
  ;;
verify)
  login
  filter=$(api filters | jq -re '.[] | select(.name == "Kept filter") | .id') || { echo "the filter is gone" >&2; exit 1; }
  api "filters/$filter" | jq -e '.enabled and .priority == 7 and .shows == "Kept show" and .resolutions == ["2160p"]' >/dev/null || { echo "the filter lost its rules" >&2; exit 1; }
  app=$(api downloaders | jq -ce '.[] | select(.name == "Kept app")') || { echo "the download app is gone" >&2; exit 1; }
  stand_in "$@"
  # Its key comes back hidden: the app puts the one it keeps in its place.
  ! echo "$app" | jq '.settings.apikey = "wrong"' | api downloaders/test --data @- >/dev/null 2>&1 || { echo "the stand-in takes any key" >&2; exit 1; }
  echo "$app" | api downloaders/test --data @- || { echo "its key is gone" >&2; exit 1; }
  ;;
esac
