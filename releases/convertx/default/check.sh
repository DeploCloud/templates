#!/bin/sh
# An account and a document it converted, the way the app's own page does.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/$path" "$@"
}
kept() {
  job=$(app history | grep -o '/results/[0-9]*' | head -n 1 | tr -dc 0-9)
  [ -n "$job" ] && app "download/1/$job/kept.html" | grep -q "Kept text"
}
case $1 in
seed)
  app register -d email=keeper@example.com -d password=Kept-by-Deplo-2026 >/dev/null
  # The page opens a job for the files to come.
  app "" >/dev/null
  printf 'Kept text\n' >"$work/kept.md"
  app upload -F "file=@$work/kept.md;type=text/markdown" >/dev/null
  app convert -d convert_to=html,pandoc --data-urlencode 'file_names=["kept.md"]' >/dev/null
  for _ in $(seq 60); do
    ! kept 2>/dev/null || break
    sleep 1
  done
  ;;
verify)
  app login -d email=keeper@example.com -d password=Kept-by-Deplo-2026 >/dev/null || { echo "cannot log in" >&2; exit 1; }
  kept || { echo "the converted document is gone" >&2; exit 1; }
  ;;
esac
