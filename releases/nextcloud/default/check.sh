#!/bin/sh
# The first setup, then a calendar event and a file that holds an app password, through the app's own API.
set -eu
url=$2
secret=Kept-by-Deplo-2026
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "OCS-APIRequest: true" -u "keeper:$secret" "$url$path" "$@"
}
# The first page answers before the database does.
status() { curl -fsS -m 30 --retry 20 --retry-delay 2 -H "Host: app.example.com" "$url/status.php"; }
case $1 in
seed)
  for _ in 1 2 3 4 5 6; do
    curl -fsS -m 240 -o /dev/null -H "Host: app.example.com" "$url/index.php" -d install=true -d adminlogin=keeper -d adminpass=$secret
    installed=$(status | jq .installed)
    [ "$installed" != true ] || break
    sleep 5
  done
  [ "$installed" = true ] || { echo "the setup failed" >&2; exit 1; }
  token=$(api "/ocs/v2.php/core/getapppassword?format=json" | jq -re .ocs.data.apppassword)
  echo "$token" | api /remote.php/dav/files/keeper/kept.txt -T -
  printf 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Kept//EN\r\nBEGIN:VEVENT\r\nUID:kept\r\nDTSTAMP:20260101T000000Z\r\nDTSTART:20260101T100000Z\r\nDTEND:20260101T110000Z\r\nSUMMARY:Kept event\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n' |
    api /remote.php/dav/calendars/keeper/personal/kept.ics -T - -H "Content-Type: text/calendar"
  ;;
verify)
  # Its code lives in the volume: a new image has to bring it up to date.
  status=$(status)
  [ "$(echo "$status" | jq -r 'select(.needsDbUpgrade | not) | .versionstring')" = "$(docker exec "$3-nextcloud-1" printenv NEXTCLOUD_VERSION)" ] ||
    { echo "it does not run the version of its image: $status" >&2; exit 1; }
  token=$(api /remote.php/dav/files/keeper/kept.txt) || { echo "the file is gone" >&2; exit 1; }
  secret=$token
  api /remote.php/dav/calendars/keeper/personal/kept.ics | grep -q "SUMMARY:Kept event" || { echo "the event or the app password is gone" >&2; exit 1; }
  ;;
esac
