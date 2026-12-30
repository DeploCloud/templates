#!/bin/sh
# The first setup and a private link, through the pages a user sees and the app's own API. The link holds the API
# secret: with another one the apps a user has connected are locked out.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
page() {
  path=$1
  shift
  curl -fsSL -m 30 -b "$jar" -c "$jar" "$url/$path" "$@"
}
field() { sed -n "s/.*name=\"$1\"[^>]* value=\"\([^\"]*\)\".*/\1/p" | head -n 1; }
login() {
  token=$(page login | field token)
  page login -o /dev/null --data-urlencode "token=$token" -d login=keeper -d password=Kept-by-Deplo-2026
  secret=$(page admin/configure | field apiSecret)
  [ -n "$secret" ] || { echo "cannot log in" >&2; exit 1; }
}
base64url() { openssl base64 -A | tr '+/' '-_' | tr -d =; }
api() {
  path=$1
  shift
  # The clock of the container may be a moment behind.
  unsigned=$(printf '{"typ":"JWT","alg":"HS512"}' | base64url).$(printf '{"iat":%s}' "$(($(date +%s) - 5))" | base64url)
  signature=$(printf %s "$unsigned" | openssl dgst -sha512 -hmac "$secret" -binary | base64url)
  curl -fsS -m 30 -H "Authorization: Bearer $unsigned.$signature" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  page install -o /dev/null
  page install -o /dev/null -d setlogin=keeper -d setpassword=Kept-by-Deplo-2026 --data-urlencode "title=Kept links" -d continent=Europe -d city=Rome -d language=en -d enableApi=on
  login
  api links -H "Content-Type: application/json" --data "{\"url\": \"https://example.com/kept\", \"title\": \"Kept link\", \"description\": \"Kept with $secret\", \"tags\": [\"kept\"], \"private\": true}" >/dev/null
  ;;
verify)
  login
  api info | jq -e '.settings.title == "Kept links"' >/dev/null || { echo "the settings are gone" >&2; exit 1; }
  api "links?visibility=private" | jq -e --arg text "Kept with $secret" 'any(.[]; .url == "https://example.com/kept" and .title == "Kept link" and .description == $text and .tags == ["kept"])' >/dev/null ||
    { echo "the link is gone, or the API secret is another one" >&2; exit 1; }
  ;;
esac
