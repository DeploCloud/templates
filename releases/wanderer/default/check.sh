#!/bin/sh
# An account with a trail, its track, a photo and its place in the search, through the app's own API.
set -eu
url=$2
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$dir/jar" -c "$dir/jar" -H "Origin: https://app.example.com" -H "X-Forwarded-For: 192.0.2.1" "$url/api/v1/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
search() { json search/trails --data '{"q": "Kept trail", "options": {}}' | jq -ce '[.hits[] | select(.name == "Kept trail")][0] | select(.)'; }
if [ "$1" = seed ]; then
  json user -X PUT --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "passwordConfirm": "Kept-by-Deplo-2026"}' >/dev/null
fi
json auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  author=$(api profile/@keeper | jq -re .actor.id)
  echo $png | base64 -d >"$dir/kept.png"
  echo '<?xml version="1.0"?><gpx version="1.1" creator="Deplo" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>Kept track</name><trkseg><trkpt lat="46.0" lon="11.0"><ele>200</ele></trkpt><trkpt lat="46.01" lon="11.01"><ele>220</ele></trkpt></trkseg></trk></gpx>' >"$dir/kept.gpx"
  api trail/form -X PUT -F "name=Kept trail" -F "description=Kept words" -F "author=$author" -F "public=false" -F "completed=false" -F "difficulty=easy" -F "lat=46" -F "lon=11" -F "distance=1300" \
    -F "gpx=@$dir/kept.gpx;type=application/gpx+xml" -F "photos=@$dir/kept.png;type=image/png" >/dev/null
  for _ in $(seq 30); do
    search >/dev/null && break
    sleep 2
  done
  search >/dev/null || { echo "the search never finds the trail" >&2; exit 1; }
  ;;
verify)
  id=$(search | jq -re .id) || { echo "the search no longer finds the trail" >&2; exit 1; }
  trail=$(api "trail/$id") || { echo "the trail is gone" >&2; exit 1; }
  echo "$trail" | jq -e '.description == "Kept words"' >/dev/null || { echo "its words are gone" >&2; exit 1; }
  api "files/trails/$id/$(echo "$trail" | jq -r .gpx)" | grep -q "Kept track" || { echo "its track is gone" >&2; exit 1; }
  [ "$(api "files/trails/$id/$(echo "$trail" | jq -r '.photos[0]')" | base64 -w 0)" = "$png" ] || { echo "its photo is gone" >&2; exit 1; }
  ;;
esac
