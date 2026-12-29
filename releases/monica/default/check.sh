#!/bin/sh
# The first account, a contact with a document, and an access key kept in a note of that contact, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "Host: app.example.com" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" -H "Accept: application/json" -H "X-Forwarded-Proto: https" -H "Host: app.example.com" "$url/api/$path" "$@"
}
form() { web "$1" | grep -o 'name="_token"[^>]*value="[^"]*"' | sed 's/.*value="//; s/"//' | head -n 1; }
login() {
  csrf=$(form login)
  web login -o /dev/null -d "_token=$csrf" -d email=keeper@example.com -d password=Kept-by-Deplo-2026
  # Signed in, the dashboard answers and no longer sends to the login.
  [ "$(web dashboard -o /dev/null -w '%{http_code}')" = 200 ] || { echo "cannot log in" >&2; exit 1; }
}
key() {
  csrf=$(form settings)
  web oauth/personal-access-tokens -H "X-CSRF-TOKEN: $csrf" -H "Content-Type: application/json" -H "Accept: application/json" --data '{"name": "Kept phone", "scopes": []}' | jq -re .accessToken
}
case $1 in
seed)
  csrf=$(form register)
  web register -o /dev/null -d "_token=$csrf" -d first_name=Kept -d last_name=Keeper -d email=keeper@example.com \
    -d password=Kept-by-Deplo-2026 -d password_confirmation=Kept-by-Deplo-2026 -d policy=policy -d lang=en
  login
  token=$(key)
  contact=$(api contacts -d first_name=Kept -d last_name=Contact -d is_birthdate_known=0 -d is_deceased=0 -d is_deceased_date_known=0 | jq -re .data.id)
  api notes -d "contact_id=$contact" --data-urlencode "body=$token" -d is_favorited=1 >/dev/null
  printf 'Kept file' | api documents -F "contact_id=$contact" -F "document=@-;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  login
  token=$(key)
  contact=$(api "contacts?query=Kept" | jq -re '.data[] | select(.last_name == "Contact") | .id') || { echo "the contact is gone" >&2; exit 1; }
  token=$(api "contacts/$contact/notes" | jq -re '.data[0].body') || { echo "its note is gone" >&2; exit 1; }
  file=$(api "contacts/$contact/documents" | jq -re '.data[] | select(.original_filename == "kept.txt") | .link') || { echo "the key made before works no more, or the document is gone" >&2; exit 1; }
  [ "$(web "${file#*://*/}")" = "Kept file" ] || { echo "the document lost its content" >&2; exit 1; }
  ;;
esac
