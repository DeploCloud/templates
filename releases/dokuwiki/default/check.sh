#!/bin/sh
# The first setup in the browser, a page with its earlier version and an uploaded picture, by the administrator.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url/$path" "$@"
}
token() { web "doku.php?id=kept&do=edit" | grep -o 'name="sectok" value="[^"]*"' | head -n 1 | cut -d '"' -f 4; }
save() { web doku.php -o /dev/null -d id=kept -d "do[save]=1" -d prefix=. -d suffix= -d target=section -d "sectok=$(token)" -d "summary=$1" -d "wikitext=$1"; }
login() {
  web doku.php -d do=login -d id=kept -d u=keeper -d p=Kept-by-Deplo-2026 -o /dev/null
  web "doku.php?id=kept" | grep -q "do=logout" || { echo "cannot log in" >&2; exit 1; }
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  web install.php -o /dev/null -d l=en -d "d[title]=Kept wiki" -d "d[acl]=on" -d "d[superuser]=keeper" -d "d[fullname]=Keeper" -d "d[email]=keeper@example.com" \
    -d "d[password]=Kept-by-Deplo-2026" -d "d[confirm]=Kept-by-Deplo-2026" -d "d[policy]=2" -d "d[license]=0" -d submit=
  login
  save "Kept first text"
  sleep 2
  save "Kept second text"
  echo "$picture" | base64 -d | web lib/exe/ajax.php -F call=mediaupload -F ns= -F "sectok=$(token)" -F "qqfile=@-;filename=kept.png;type=image/png" | jq -e .success >/dev/null
  ;;
verify)
  login
  web "doku.php?id=kept&do=export_raw" | grep -q "Kept second text" || { echo "the page is gone" >&2; exit 1; }
  first=$(web "doku.php?id=kept&do=revisions" | grep -o 'rev=[0-9]*' | sort -u | head -n 1)
  web "doku.php?id=kept&do=export_raw&$first" | grep -q "Kept first text" || { echo "its earlier version is gone" >&2; exit 1; }
  [ "$(web "lib/exe/fetch.php?media=kept.png" | base64 -w 0)" = "$picture" ] || { echo "the picture is gone" >&2; exit 1; }
  ;;
esac
