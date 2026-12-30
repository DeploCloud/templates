#!/bin/sh
# The first setup, then a page with a photo and a link somebody clicked, the way the app's own forms send them.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
touch "$work/jar"
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
token() { web "$1" | sed -n 's/.*name="_token" value="\([^"]*\)".*/\1/p' | head -n 1; }
page() { curl -fsS -m 30 -H "Host: app.example.com" "$url/@keeper"; }
case $1 in
seed)
  csrf=$(token "?3")
  web db -o /dev/null --data-urlencode "_token=$csrf" -d database=SQLite
  web create-admin -o /dev/null --data-urlencode "_token=$csrf" -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d handle=keeper -d name=Keeper
  web options -o /dev/null --data-urlencode "_token=$csrf" -d register=No -d verify=No -d page=No -d "app=Kept site"
  csrf=$(token login)
  web login -o /dev/null --data-urlencode "_token=$csrf" -d email=keeper@example.com -d password=Kept-by-Deplo-2026
  csrf=$(token studio/page)
  web studio/page -o /dev/null -F "_token=$csrf" -F littlelink_name=keeper -F name=Keeper --form-string "pageDescription=<p>Kept text</p>" -F "image=@$work/kept.png;type=image/png"
  web studio/edit-link -o /dev/null --data-urlencode "_token=$csrf" -d typename=link -d "title=Kept link" --data-urlencode link=https://example.com/kept
  id=$(page | sed -n 's/.*<a id="\([0-9]*\)" class="button.*/\1/p' | head -n 1)
  [ "$(web "going/$id" -o /dev/null -w '%{redirect_url}')" = https://example.com/kept ] || { echo "the link leads nowhere: $id $(page | tail -c 3000)" >&2; exit 1; }
  ;;
verify)
  csrf=$(token login)
  home=$(web login -o /dev/null -w '%{redirect_url}' --data-urlencode "_token=$csrf" -d email=keeper@example.com -d password=Kept-by-Deplo-2026)
  case $home in */dashboard) ;; *) echo "cannot log in: $home" >&2; exit 1 ;; esac
  page >"$work/page" || { echo "the page is gone" >&2; exit 1; }
  grep -q "Kept text" "$work/page" && grep -q "Kept link" "$work/page" || { echo "the page lost its text or its link" >&2; exit 1; }
  photo=$(grep -o 'assets/img/1_[0-9]*\.png' "$work/page" | head -n 1)
  web "$photo" | cmp -s - "$work/kept.png" || { echo "the photo is gone: $photo" >&2; exit 1; }
  web studio/links >"$work/links"
  tr -d '\n' <"$work/links" | grep -q 'Kept link' || { echo "the link is gone from the panel" >&2; exit 1; }
  ;;
esac
