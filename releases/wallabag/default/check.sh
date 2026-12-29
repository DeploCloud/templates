#!/bin/sh
# An app's key, then an article with a tag and a picture the app stores itself, taken from GitHub, through the app's own pages and API.
set -eu
url=$2
password=$(docker exec "$3-wallabag-1" printenv WALLABAG_PASSWORD)
jar=$(mktemp)
page=$(mktemp)
trap 'rm -f "$jar" "$page" "$page.form"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url$path" "$@"
}
# token <page> <field>: the value of a hidden field.
token() { web "$1" | tr '\n' ' ' | grep -o '<input[^>]*>' | grep -F "name=\"$2\"" | sed 's/.* value="\([^"]*\)".*/\1/'; }
login() {
  : >"$jar"
  web /login_check -o /dev/null --data-urlencode "_csrf_token=$(token /login _csrf_token)" -d _username=wallabag --data-urlencode "_password=$1"
  web /developer -o /dev/null -w '%{http_code}' | grep -q 200
}
! login wallabag || { echo "the password everybody knows opens it" >&2; exit 1; }
login "$password" || { echo "cannot log in" >&2; exit 1; }
api() {
  path=$1
  shift
  web "/api/$path" -H "Authorization: Bearer $access" "$@"
}
# The key of an app, as the page of the developer shows it.
key() { web /developer | tr '\n' ' ' | grep -o '<strong><code>[^<]*' | sed 's/.*>//' | sed -n "$1p"; }
sign() {
  access=$(web /oauth/v2/token -d grant_type=password -d "client_id=$(key 1)" -d "client_secret=$(key 2)" -d username=wallabag --data-urlencode "password=$password" |
    jq -re .access_token) || { echo "the key of the app is gone" >&2; exit 1; }
}
case $1 in
seed)
  # The settings page sends all its fields back as they are, except the one that keeps the pictures.
  web /settings >"$page"
  python3 -c '
import sys, urllib.parse
from html.parser import HTMLParser
class Form(HTMLParser):
    fields, label, wanted = {}, None, None
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "input" and attrs.get("name", "").startswith("craue"): self.fields[attrs.get("id")] = [attrs["name"], attrs.get("value") or ""]
        if tag == "label": self.label = attrs.get("for")
    def handle_data(self, data):
        if "Download images locally" in data: self.wanted = self.label
form = Form()
form.feed(sys.stdin.read())
form.fields[form.wanted][1] = "1"
print(urllib.parse.urlencode([tuple(field) for field in form.fields.values()]), end="")' <"$page" >"$page.form"
  [ "$(web /settings -o /dev/null -w '%{http_code}' --data @"$page.form")" = 302 ] || { echo "the settings are not saved" >&2; exit 1; }
  web /developer/client/create -o /dev/null --data-urlencode "client[_token]=$(token /developer/client/create 'client[_token]')" -d 'client[name]=Kept app' -d 'client[redirect_uris]=' -d 'client[save]='
  sign
  api entries.json --data-urlencode "url=http://localhost/kept" --data-urlencode "title=Kept article" -d tags=kept -d starred=1 \
    --data-urlencode 'content=<p>Kept text</p><p><img src="https://raw.githubusercontent.com/wallabag/wallabag/c9c8bac6089a3266ae7fa4d1cd7e2a335ff7d955/app/Resources/static/themes/_global/img/list.png"></p>' >/dev/null
  ;;
verify)
  sign
  article=$(api "entries.json?tags=kept&starred=1" | jq -ce '._embedded.items[] | select(.title == "Kept article" and (.content | contains("Kept text")))') || { echo "the article is gone" >&2; exit 1; }
  image=$(echo "$article" | jq -r .content | grep -o '/assets/images/[^"]*') || { echo "the article lost its picture: $article" >&2; exit 1; }
  [ "$(web "$image" -o /dev/null -w '%{content_type}')" = image/png ] || { echo "its picture is gone" >&2; exit 1; }
  ;;
esac
