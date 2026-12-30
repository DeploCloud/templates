#!/bin/sh
# The first account, made with the code the app writes for its owner, and two pushes of it: a password behind a passphrase and a file.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Accept: text/html" "$url/$path" "$@"
}
# Sends a form of the page $1.
form() {
  path=$1
  shift
  csrf=$(web "$path" | sed -n 's/.*<meta name="csrf-token" content="\([^"]*\)".*/\1/p')
  web "$path" -H "X-CSRF-Token: $csrf" "$@"
}
shown() { sed -n 's|.*<pre class="mb-0 w-100 text-break text-wrap text-center">\([^<]*\)</pre>.*|\1|p' | head -n 1; }
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/api/v2/pushes$path" "$@"
}
case $1 in
seed)
  # The code is made when its page is first opened.
  web first_run >/dev/null
  code=$(docker exec "$3-password-pusher-1" cat storage/first_run_boot_code.txt)
  form first_run -o /dev/null --data-urlencode "user[boot_code]=$code" -d user[email]=keeper@example.com -d user[password]=Kept-by-Deplo-2026
  token=$(web users/token | shown)
  [ -n "$token" ] || { echo "no API token" >&2; exit 1; }
  api .json -H "Content-Type: application/json" --data '{"push": {"payload": "kept-secret", "passphrase": "kept", "name": "Kept push", "note": "Kept note", "expire_after_days": 90, "expire_after_views": 100}}' >/dev/null
  printf 'Kept file' >"$work/kept.txt"
  api .json -F "push[kind]=file" -F "push[payload]=Kept text" -F "push[name]=Kept file" -F "push[expire_after_days]=90" -F "push[expire_after_views]=100" -F "push[files][]=@$work/kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  form users/sign_in -o /dev/null -d user[email]=keeper@example.com -d user[password]=Kept-by-Deplo-2026
  # Only a new token is ever shown whole.
  token=$(form users/token -d _method=delete | shown)
  [ -n "$token" ] || { echo "cannot log in" >&2; exit 1; }
  pushes=$(api /active.json)
  secret=$(echo "$pushes" | jq -re '.[] | select(.name == "Kept push" and .note == "Kept note") | .url_token') || { echo "the push is gone: $pushes" >&2; exit 1; }
  api "/$secret.json?passphrase=kept" | jq -e '.payload == "kept-secret"' >/dev/null || { echo "the push lost its password" >&2; exit 1; }
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/api/v2/pushes/$secret.json")" = 401 ] || { echo "the push lost its passphrase" >&2; exit 1; }
  file=$(echo "$pushes" | jq -re '.[] | select(.name == "Kept file") | .url_token') || { echo "the file is not listed" >&2; exit 1; }
  file=$(api "/$file.json" | jq -re '.files[] | select(.filename == "kept.txt") | .url')
  file=$(curl -fsS -m 30 -o /dev/null -w '%{redirect_url}' "$url/${file#*://*/}")
  [ "$(curl -fsS -m 30 "$url/${file#*://*/}")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
