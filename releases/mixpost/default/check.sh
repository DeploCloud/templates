#!/bin/sh
# The first setup, a tag, a draft with an uploaded picture and the secret of a connected service, the way the app's pages send them.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
token() { web "$1" | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p'; }
send() { path=$1; shift; web "$path" -o /dev/null -w '%{redirect_url}' -H "X-CSRF-TOKEN: $csrf" -H "Content-Type: application/json" "$@"; }
# What a page shows is in the page as JSON.
page() {
  web "$1" | python3 -c '
import html, re, sys
page = sys.stdin.read()
found = re.search(r"<script[^>]*data-page[^>]*>(.*?)</script>", page, re.S)
print(found[1] if found else html.unescape(re.search(r"data-page=\"([^\"]*)\"", page)[1]))' | jq -c .props
}
case $1 in
seed)
  csrf=$(token installation)
  home=$(send installation --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "password_confirmation": "Kept-by-Deplo-2026", "timezone": "UTC"}')
  case $home in "" | */installation) echo "the setup fails: $home" >&2; exit 1 ;; esac
  csrf=$(token posts/create)
  send tags --data '{"name": "Kept tag", "hex_color": "#2878c8"}' >/dev/null
  tag=$(page posts/create | jq -re '.tags[] | select(.name == "Kept tag") | .id')
  picture=$(web media/upload -H "X-CSRF-TOKEN: $csrf" -H "Accept: application/json" -F "file=@$work/kept.png;type=image/png" | jq -re .id)
  post=$(send posts/store --data "{\"accounts\": [], \"tags\": [$tag], \"date\": \"2099-01-02\", \"time\": \"10:00\", \"versions\": [{\"account_id\": 0, \"is_original\": true, \"content\": [{\"body\": \"<div>Kept text</div>\", \"media\": [$picture]}]}]}")
  case $post in */posts/*) ;; *) echo "the draft is not saved: $post" >&2; exit 1 ;; esac
  send admin/services/facebook -X PUT --data '{"active": true, "configuration": {"client_id": "kept-id", "client_secret": "kept-secret", "api_version": "v25.0"}}' >/dev/null
  ;;
verify)
  csrf=$(token login)
  send login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  page posts >"$work/posts" || { echo "cannot log in" >&2; exit 1; }
  post=$(jq -ce '[.posts.data[] | select(.versions[0].content[0].body == "<div>Kept text</div>")][0] | values' "$work/posts") || { echo "the draft is gone: $(jq -c .posts.data "$work/posts")" >&2; exit 1; }
  echo "$post" | jq -e '.tags[0].name == "Kept tag"' >/dev/null || { echo "the draft lost its tag: $post" >&2; exit 1; }
  picture=$(echo "$post" | jq -re '.versions[0].content[0].media[0].url') || { echo "the draft lost its picture: $post" >&2; exit 1; }
  web "${picture#https://app.example.com/}" | cmp -s - "$work/kept.png" || { echo "the picture is gone: $picture" >&2; exit 1; }
  page admin/services >"$work/services"
  jq -e '.services.facebook.configuration | .client_id == "kept-id" and .client_secret == "kept-secret"' "$work/services" >/dev/null || { echo "the service lost its secret: $(jq -c .services.facebook "$work/services")" >&2; exit 1; }
  ;;
esac
