#!/bin/sh
# The first setup, a file that holds an app password, a contact and a calendar with an event, through the app's own API.
# The app password opens the file again the way a sync app does.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(json auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  json setup --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  key=$(json auth/app-passwords --data '{"label": "Kept phone"}' | jq -re .password)
  home=$(api folders | jq -re '.[0].id')
  { echo "$key"; seq 20000; } | api files/upload -F "folder_id=$home" -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  book=$(json address-books --data '{"name": "Kept book"}' | jq -re .id)
  json "address-books/$book/contacts" --data '{"first_name": "Kept", "last_name": "Contact", "full_name": "Kept Contact", "email": [{"email": "contact@example.com", "type": "work", "is_primary": true}], "phone": []}' >/dev/null
  calendar=$(json calendars --data '{"name": "Kept calendar", "color": "#3366CC"}' | jq -re .id)
  json "calendars/$calendar/events" --data '{"summary": "Kept event", "description": "Kept text", "start_time": "2099-01-05T09:00:00Z", "end_time": "2099-01-05T10:00:00Z", "all_day": false}' >/dev/null
  ;;
verify)
  login
  home=$(api folders | jq -re '.[0].id')
  file=$(api "files?folder_id=$home" | jq -re '.[] | select(.name == "kept.txt") | .id') || { echo "the file is gone" >&2; exit 1; }
  key=$(api "files/$file" | sed -n 1p)
  sum=$({ echo "$key"; seq 20000; } | sha256sum)
  [ "$(api "files/$file" | sha256sum)" = "$sum" ] || { echo "the file is damaged" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -u "keeper:$key" "$url/webdav/kept.txt" | sha256sum)" = "$sum" ] || { echo "the app password is gone" >&2; exit 1; }
  book=$(api address-books | jq -re '.[] | select(.name == "Kept book") | .id') || { echo "the address book is gone" >&2; exit 1; }
  api "address-books/$book/contacts" | jq -e 'any(.[]; .full_name == "Kept Contact" and .email[0].email == "contact@example.com")' >/dev/null || { echo "the contact is gone" >&2; exit 1; }
  calendar=$(api calendars | jq -re '.[] | select(.name == "Kept calendar") | .id') || { echo "the calendar is gone" >&2; exit 1; }
  api "calendars/$calendar/events?start=2099-01-01T00:00:00Z&end=2099-02-01T00:00:00Z" | jq -e 'any(.[]; .summary == "Kept event" and .description == "Kept text")' >/dev/null || { echo "the event is gone" >&2; exit 1; }
  ;;
esac
