#!/bin/sh
# The first account with its two-factor code, an uploaded file behind a password in a folder, a short link, a theme and an icon.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/api/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
key=KVKFKRCPNZQUYMLXKVKFKRCPNZQUYMLX
code() {
  python3 -c 'import base64, hmac, struct, sys, time
digest = hmac.digest(base64.b32decode(sys.argv[1]), struct.pack(">Q", int(time.time()) // 30), "sha1")
at = digest[-1] & 15
print("%06d" % ((struct.unpack(">I", digest[at:at + 4])[0] & 0x7fffffff) % 1000000))' "$key"
}
user='"username": "keeper", "password": "Kept-by-Deplo-2026"'
case $1 in
seed)
  json setup --data "{$user}" >/dev/null
  json auth/login --data "{$user}" >/dev/null
  folder=$(json user/folders --data '{"name": "Kept folder"}' | jq -re .id)
  printf 'Kept file' | api upload -H "X-Zipline-Filename: kept" -H "X-Zipline-Folder: $folder" -H "X-Zipline-Password: Kept-secret-2026" \
    -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  json user/urls --data '{"destination": "https://example.com/kept", "vanity": "kept"}' >/dev/null
  json server/settings -X PATCH --data '{"mfaTotpEnabled": true}' >/dev/null
  json user/mfa/totp --data "{\"code\": \"$(code)\", \"secret\": \"$key\"}" >/dev/null
  docker exec "$3-zipline-1" sh -c 'echo "{\"name\": \"Kept theme\", \"colorScheme\": \"dark\", \"primaryColor\": \"gray\", \"mainBackgroundColor\": \"#123456\"}" >themes/kept.theme.json; printf "Kept icon" >public/favicon.ico'
  ;;
verify)
  json auth/login --data "{$user}" | jq -e '.totp == true' >/dev/null || { echo "it no longer asks for the code" >&2; exit 1; }
  json auth/login --data "{$user, \"code\": \"$(code)\"}" | jq -e .user.id >/dev/null || { echo "it refuses the code" >&2; exit 1; }
  file=$(api user/folders | jq -re '.[] | select(.name == "Kept folder") | .files[] | select(.name == "kept.txt") | .id') || { echo "the folder or its file is gone" >&2; exit 1; }
  [ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/raw/kept.txt")" != 200 ] || { echo "the file opens without its password" >&2; exit 1; }
  token=$(json "user/files/$file/password" --data '{"password": "Kept-secret-2026"}' | jq -re .token) || { echo "the file lost its password" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/raw/kept.txt" -G --data-urlencode "token=$token")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  to=$(curl -s -m 30 -o /dev/null -w '%{redirect_url}' "$url/go/kept")
  [ "$to" = https://example.com/kept ] || { echo "the short link is gone: $to" >&2; exit 1; }
  api server/themes | jq -e '.themes[] | select(.name == "Kept theme" and .mainBackgroundColor == "#123456")' >/dev/null || { echo "the theme is gone" >&2; exit 1; }
  docker exec "$3-zipline-1" grep -q "Kept icon" public/favicon.ico || { echo "the icon is gone" >&2; exit 1; }
  ;;
esac
