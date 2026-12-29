#!/bin/sh
# A place, a day of history imported from a file, the file itself, and the key of a connected photo library.
set -eu
url=$2
password=$(docker exec "$3-dawarich-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
file=$(mktemp)
trap 'rm -f "$jar" "$file"' EXIT
cat >"$file" <<'GPX'
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Kept" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>Kept walk</name><trkseg>
<trkpt lat="45.4641" lon="9.1919"><time>2026-01-02T10:00:00Z</time></trkpt>
<trkpt lat="45.4650" lon="9.1930"><time>2026-01-02T10:01:00Z</time></trkpt>
<trkpt lat="45.4660" lon="9.1941"><time>2026-01-02T10:02:00Z</time></trkpt>
</trkseg></trk></gpx>
GPX
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  web "api/v1/$path" -H "Authorization: Bearer ${key:-}" "$@"
}
token() { web "$1" | sed -n 's/.*name="authenticity_token" value="\([^"]*\)".*/\1/p' | head -n 1; }
login() { curl -sS -m 60 -H "Host: app.example.com" "$url/api/v1/auth/login" -d email=demo@dawarich.app --data-urlencode "password=$1"; }
key=$(login "$password" | jq -re .api_key) || { echo "cannot log in" >&2; exit 1; }
login safepassword | jq -e .api_key >/dev/null && { echo "it still takes the password everybody knows" >&2; exit 1; }
web users/sign_in -o /dev/null --data-urlencode "authenticity_token=$(token users/sign_in)" --data-urlencode "user[email]=demo@dawarich.app" --data-urlencode "user[password]=$password"
case $1 in
seed)
  api places -o /dev/null -d "place[name]=Kept place" -d "place[latitude]=45.4642" -d "place[longitude]=9.19" -d "place[note]=Kept text"
  import=$(api imports -F "file=@$file;filename=kept.gpx" | jq -re .id)
  for _ in $(seq 60); do
    status=$(api "imports/$import" | jq -r .status)
    [ "$status" != completed ] || break
    sleep 2
  done
  [ "$status" = completed ] || { echo "the import is $status" >&2; exit 1; }
  web settings/integrations -o /dev/null -X PATCH --data-urlencode "authenticity_token=$(token settings/integrations)" -d service=immich -d connection_action=save \
    --data-urlencode "settings[immich_url]=http://203.0.113.10:2283" --data-urlencode "settings[immich_api_key]=Kept-by-Deplo-2026"
  ;;
verify)
  api places | jq -e '[.. | objects | select(.name? == "Kept place" and .note? == "Kept text")] | length == 1' >/dev/null || { echo "the place is gone" >&2; exit 1; }
  api "points?start_at=2026-01-02T00:00:00Z&end_at=2026-01-03T00:00:00Z" | jq -e 'length == 3' >/dev/null || { echo "the history is gone" >&2; exit 1; }
  import=$(api imports | jq -re '.[] | select(.name == "kept.gpx" and .status == "completed") | .id') || { echo "the import is gone" >&2; exit 1; }
  link=$(web "imports/$import/download" -o /dev/null -w '%{redirect_url}')
  web "${link#*://*/}" | cmp -s - "$file" || { echo "the imported file is gone: $link" >&2; exit 1; }
  web "settings/integrations?service=immich" | grep -q Kept-by-Deplo-2026 || { echo "the photo library lost its key" >&2; exit 1; }
  ;;
esac
