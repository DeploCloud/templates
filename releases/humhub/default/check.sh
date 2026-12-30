#!/bin/sh
# The first visit's setup, then a post of the administrator with a file.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
get() {
  link=$1
  shift
  curl -fsSL -m 120 -b "$work/jar" -c "$work/jar" --connect-to "app.example.com:80:${url#http://}" -H "X-CSRF-Token: $csrf" "$link" "$@" || { echo "$link is refused" >&2; return 1; }
}
csrf=
# page <route> <query>: a page, whichever form its address has.
page() {
  route=$1 query=$2
  shift 2
  case $style in
  plain) get "http://app.example.com/index.php?r=$route&$query" "$@" ;;
  *) get "http://app.example.com/$route?$query" "$@" ;;
  esac
}
token() { tr '\n' ' ' | sed -n 's/.*<meta name="csrf-token" content="\([^"]*\)".*/\1/p'; }
for _ in $(seq 60); do
  start=$(get http://app.example.com/ -o "$work/start" -w '%{url_effective}' 2>/dev/null) && break
  sleep 3
done
case $start in *index.php*r=*) style=plain ;; *) style=short ;; esac
login() {
  csrf=$(page user/auth/login '' | token)
  csrf=$(page user/auth/login '' --data-urlencode "Login[username]=keeper" | token)
  page user/auth/password '' -o /dev/null --data-urlencode "Login[password]=Kept-by-Deplo-2026"
  page dashboard/dashboard '' >"$work/home"
  csrf=$(token <"$work/home")
  grep -q 'user/auth/logout\|user%2Fauth%2Flogout' "$work/home"
}
stream() { page dashboard/dashboard/stream 'StreamQuery%5Blimit%5D=20' -H 'X-Requested-With: XMLHttpRequest'; }
case $1 in
seed)
  case $start in
  *installer*)
    page installer/setup/database '' -o "$work/setup" --data-urlencode "DatabaseForm[hostname]=humhub-db" --data-urlencode "DatabaseForm[database]=humhub" --data-urlencode "DatabaseForm[username]=humhub"
    ;;
  esac
  page installer/config/basic '' -o /dev/null --data-urlencode "ConfigBasicForm[name]=Kept network"
  page installer/config/localisation '' -o /dev/null -d "LocalisationForm[language]=en-US" -d "LocalisationForm[timeZone]=UTC"
  page installer/config/use-case '' -o /dev/null -d "UseCaseForm[useCase]=other"
  page installer/config/admin '' -o "$work/admin" -d "User[username]=keeper" --data-urlencode "User[email]=keeper@example.com" -d "Password[newPassword]=Kept-by-Deplo-2026" -d "Password[newPasswordConfirm]=Kept-by-Deplo-2026" \
    -d "Profile[firstname]=Kept" -d "Profile[lastname]=Keeper" -d save=1
  page installer/config/sample-data '' -o "$work/finish" -d "SampleDataForm[sampleData]=0"
  login || { echo "the setup does not end: $start $(sed 's/<[^>]*>//g' "$work/admin" "$work/finish" "$work/home" | tr -s ' \n' ' ' | cut -c1-3000)" >&2; exit 1; }
  space=$(page space/browse/search-json 'keyword=Welcome' | jq -re '.[0].guid')
  printf 'Kept file' >"$work/kept.txt"
  file=$(page file/file/upload '' -F "files[]=@$work/kept.txt;type=text/plain" | jq -re '.files[0].guid')
  page post/post/post "cguid=$space" -o /dev/null -H 'X-Requested-With: XMLHttpRequest' --data-urlencode "Post[message]=Kept post" -d "fileList[]=$file"
  ;;
verify)
  login || { echo "cannot sign in" >&2; exit 1; }
  stream | jq -r '.content[].output' >"$work/stream"
  grep -q 'Kept post' "$work/stream" || { echo "the post is gone" >&2; exit 1; }
  file=$(grep -oE 'guid(=|%3D)[0-9a-f-]{36}' "$work/stream" | grep -oE '[0-9a-f-]{36}$' | sort -u)
  for guid in $file; do
    [ "$(page file/file/download "guid=$guid" 2>/dev/null)" = "Kept file" ] && exit 0
  done
  echo "the file of the post is gone" >&2
  exit 1
  ;;
esac
