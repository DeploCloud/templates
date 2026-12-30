#!/bin/sh
# An account and a book it tracks, with its score and notes.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "Origin: https://app.example.com" "$url/$path" "$@"
}
form() {
  path=$1
  shift
  token=$(web "$path" | sed -n 's/.*name="csrfmiddlewaretoken" value="\([^"]*\)".*/\1/p' | head -n 1)
  web "$path" -o /dev/null -w '%{http_code}' --data-urlencode "csrfmiddlewaretoken=$token" "$@"
}
case $1 in
seed)
  [ "$(form accounts/signup/ -d username=keeper -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026)" = 302 ] || { echo "cannot sign up" >&2; exit 1; }
  form create -d media_type=book --data-urlencode "title=Kept book" -d score=8.5 -d progress=42 --data-urlencode "status=In progress" --data-urlencode "notes=Kept notes" >/dev/null
  ;;
verify)
  [ "$(form accounts/login/ -d login=keeper -d password=Kept-by-Deplo-2026)" = 302 ] || { echo "cannot log in" >&2; exit 1; }
  list=$(web export/csv)
  for kept in "Kept book" "Kept notes" 8.5 42; do
    echo "$list" | grep '"Kept book"' | grep -q "\"$kept\"" || { echo "the book, or its $kept, is gone: $list" >&2; exit 1; }
  done
  web keeper/book | grep -q "Kept book" || { echo "the list does not show the book" >&2; exit 1; }
  ;;
esac
