#!/bin/sh
# A calendar with an event and an address book with a contact, written the way a phone does.
set -eu
password=$(docker exec "$3-radicale-1" printenv ADMIN_PASSWORD)
url=$2/admin
dav() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/$path" "$@"
}
name() {
  dav "$1/" -X PROPFIND -H "Depth: 0" --data '<propfind xmlns="DAV:"><prop><displayname/></prop></propfind>'
}
case $1 in
seed)
  dav kept-calendar/ -X MKCOL --data '<mkcol xmlns="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav"><set><prop><resourcetype><collection/><C:calendar/></resourcetype><displayname>Kept calendar</displayname></prop></set></mkcol>'
  dav kept-contacts/ -X MKCOL --data '<mkcol xmlns="DAV:" xmlns:C="urn:ietf:params:xml:ns:carddav"><set><prop><resourcetype><collection/><C:addressbook/></resourcetype><displayname>Kept contacts</displayname></prop></set></mkcol>'
  printf 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Kept//EN\r\nBEGIN:VEVENT\r\nUID:kept\r\nDTSTAMP:20260101T000000Z\r\nDTSTART:20260102T100000Z\r\nDTEND:20260102T110000Z\r\nSUMMARY:Kept event\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n' |
    dav kept-calendar/kept.ics -X PUT -H "Content-Type: text/calendar" --data-binary @-
  printf 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:kept\r\nFN:Kept contact\r\nN:contact;Kept;;;\r\nEMAIL:keeper@example.com\r\nEND:VCARD\r\n' |
    dav kept-contacts/kept.vcf -X PUT -H "Content-Type: text/vcard" --data-binary @-
  ;;
verify)
  name kept-calendar | grep -q "Kept calendar" || { echo "the calendar is gone" >&2; exit 1; }
  name kept-contacts | grep -q "Kept contacts" || { echo "the address book is gone" >&2; exit 1; }
  dav kept-calendar/kept.ics | grep -q "SUMMARY:Kept event" || { echo "the event is gone" >&2; exit 1; }
  dav kept-contacts/kept.vcf | grep -q "EMAIL:keeper@example.com" || { echo "the contact is gone" >&2; exit 1; }
  ;;
esac
