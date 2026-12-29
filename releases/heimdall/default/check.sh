#!/bin/sh
# A second user with a password and a picture, and a tile of theirs with an uploaded icon.
set -eu
url=$2
password=$(docker exec "$3-heimdall-auth-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
icon=$(mktemp)
trap 'rm -f "$jar" "$icon"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$icon"
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -u "admin:$password" "$url/$path" "$@"
}
post() {
  path=$1
  token=$(web "$2" | sed -n 's/.*name="_token" value="\([^"]*\)".*/\1/p' | head -n 1)
  shift 2
  web "$path" -o /dev/null -F "_token=$token" "$@"
}
login() {
  user=$(web userselect | grep -o 'userselect/[0-9]*' | tail -n 1)
  web "$user" -o /dev/null
  [ "$(web "" -o /dev/null -w '%{http_code}')" = 302 ] || { echo "the user has no password" >&2; exit 1; }
  post login login -F password=Kept-by-Deplo-2026
}
picture() { web "$(echo "$1" | grep -o "storage/$2/[^\"')?]*" | head -n 1)" | cmp -s - "$icon"; }
n=0
until web users/create 2>/dev/null | grep -q _token; do
  n=$((n + 1))
  [ $n -lt 60 ] || { echo "the dashboard does not answer" >&2; exit 1; }
  sleep 2
done
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "the page asks for no password" >&2; exit 1; }
case $1 in
seed)
  post users users/create -F username=keeper -F email=keeper@example.com -F password=Kept-by-Deplo-2026 -F password_confirmation=Kept-by-Deplo-2026 -F public_front=0 \
    -F "file=@$icon;filename=kept.png;type=image/png"
  login
  post items items/create -F "title=Kept site" -F url=https://kept.example.com -F "appdescription=Kept text" -F colour=#161b1f -F pinned=1 -F "tags[]=0" -F appid=null \
    -F "file=@$icon;filename=kept.png;type=image/png"
  ;;
verify)
  users=$(web userselect)
  echo "$users" | grep -q keeper || { echo "the user is gone" >&2; exit 1; }
  picture "$users" avatars || { echo "the user lost their picture" >&2; exit 1; }
  login
  page=$(web "")
  echo "$page" | grep -q "https://kept.example.com" && echo "$page" | grep -q "Kept site" || { echo "the tile is gone, or its owner cannot log in" >&2; exit 1; }
  picture "$page" icons || { echo "the tile lost its icon" >&2; exit 1; }
  ;;
esac
