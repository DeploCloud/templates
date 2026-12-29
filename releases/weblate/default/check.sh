#!/bin/sh
# A project with an uploaded text file, its German translation and a screenshot, through the app's own API.
set -eu
url=$2
name=$(docker exec "$3-weblate-1" printenv WEBLATE_ADMIN_EMAIL)
password=$(docker exec "$3-weblate-1" printenv WEBLATE_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "Origin: https://${url#http://}" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 90 -H "X-Forwarded-Proto: https" -H "Authorization: Token $token" "$url/api/$path" "$@"
}
# post <path> <field>...
post() {
  path=$1
  shift
  csrf=$(web "$path" | sed -n 's/.*name="csrfmiddlewaretoken" value="\([^"]*\)".*/\1/p' | head -n 1)
  web "$path" -o /dev/null --data-urlencode "csrfmiddlewaretoken=$csrf" --data-urlencode "password=$password" "$@"
}
post accounts/login/ --data-urlencode "username=$name"
# The page shows the API key only to who has just confirmed the password.
post "accounts/auth/first-factor/verify/?target=sensitive" -d target=sensitive
token=$(web accounts/profile/ | grep -o 'wlu_[A-Za-z0-9]*' | head -n 1) && [ -n "$token" ] || { echo "cannot log in" >&2; exit 1; }
unit() { api "translations/kept/strings/de/units/" | jq -ce '.results[] | select(.context == "kept")'; }
case $1 in
seed)
  api projects/ -d name=Kept -d slug=kept -d web=https://kept.example.com/ >/dev/null
  echo '{"kept": "Kept text"}' >"$work/en.json"
  api projects/kept/components/ -F "docfile=@$work/en.json" -F name=Strings -F slug=strings -F file_format=json -F new_lang=add >/dev/null
  for _ in $(seq 60); do
    api components/kept/strings/translations/ -d language_code=de >"$work/answer" 2>&1 && break
    sleep 2
  done
  for _ in $(seq 60); do
    id=$(unit 2>/dev/null | jq -r .id) && [ -n "$id" ] && break
    sleep 2
  done
  [ -n "${id:-}" ] || { echo "no German translation: $(cat "$work/answer")" >&2; exit 1; }
  api "units/$id/" -X PATCH -H "Content-Type: application/json" --data '{"state": 20, "target": ["Behalten"]}' >/dev/null
  api screenshots/ -F "image=@$work/kept.png;type=image/png" -F "name=Kept screenshot" -F project_slug=kept -F component_slug=strings -F language_code=en >/dev/null
  ;;
verify)
  unit | jq -e '.source == ["Kept text"] and .target == ["Behalten"] and .state == 20' >/dev/null || { echo "the translation is gone" >&2; exit 1; }
  api translations/kept/strings/de/file/ | jq -e '.kept == "Behalten"' >/dev/null || { echo "the translated file is gone" >&2; exit 1; }
  id=$(api screenshots/ | jq -re '.results[] | select(.name == "Kept screenshot") | .url | capture("/(?<id>[0-9]+)/$").id') || { echo "the screenshot is gone" >&2; exit 1; }
  api "screenshots/$id/file/" | cmp -s - "$work/kept.png" || { echo "its picture is gone" >&2; exit 1; }
  ;;
esac
