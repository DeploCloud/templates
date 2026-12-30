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
case $1 in
seed)
  curl -fsS -m 280 -o /dev/null -H "Host: app.example.com" "$url/index.php" -d install=true -d adminlogin=keeper -d adminpass=$secret
  curl -fsS -m 30 -H "Host: app.example.com" "$url/status.php" | jq -e .installed >/dev/null || { echo "the setup failed" >&2; exit 1; }
  token=$(api "/ocs/v2.php/core/getapppassword?format=json" | jq -re .ocs.data.apppassword)
  echo "$token" | api /remote.php/dav/files/keeper/kept.txt -T -
  printf 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Kept//EN\r\nBEGIN:VEVENT\r\nUID:kept\r\nDTSTAMP:20260101T000000Z\r\nDTSTART:20260101T100000Z\r\nDTEND:20260101T110000Z\r\nSUMMARY:Kept event\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n' |
    api /remote.php/dav/calendars/keeper/personal/kept.ics -T - -H "Content-Type: text/calendar"
  ;;
verify)
  token=$(api /remote.php/dav/files/keeper/kept.txt) || { echo "the file is gone" >&2; exit 1; }
  secret=$token
  api /remote.php/dav/calendars/keeper/personal/kept.ics | grep -q "SUMMARY:Kept event" || { echo "the event or the app password is gone" >&2; exit 1; }
  ;;
esac
