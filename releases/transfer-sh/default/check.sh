#!/bin/sh
# Two shared files, one of them encrypted, each with its limit of downloads, through the app's own API.
set -eu
url=$2
box=$3-transfer-sh-1
env() { docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$box" | sed -n "s/^$1=//p"; }
send() {
  name=$1
  shift
  curl -fsS -m 30 -o /dev/null -u "$(env HTTP_AUTH_USER):$(env HTTP_AUTH_PASS)" "$url/$name" -T - "$@"
}
case $1 in
seed)
  printf 'Kept file' | send kept.txt -H "Max-Downloads: 50" -H "Max-Days: 7"
  printf 'Kept secret' | send secret.txt -H "X-Encrypt-Password: Kept-by-Deplo-2026"
  ;;
verify)
  # Only who shared a file has its link: here the folder's name gives it back.
  files=$(docker cp "$box:/data" - | tar t)
  link() { echo "$files" | sed -n "s|^data/\(.*/$1\)\$|\1|p" | head -n 1; }
  file=$(link kept.txt)
  secret=$(link secret.txt)
  [ -n "$file" ] && [ -n "$secret" ] || { echo "the files are gone" >&2; exit 1; }
  left=$(curl -fsSI -m 30 "$url/$file" | tr -d '\r' | awk 'tolower($1) == "x-remaining-downloads:" {print $2}')
  case $left in 4? | 50) ;; *) echo "the file lost its limit: $left" >&2; exit 1 ;; esac
  [ "$(curl -fsS -m 30 "$url/get/$file")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -H "X-Decrypt-Password: Kept-by-Deplo-2026" "$url/get/$secret")" = "Kept secret" ] || { echo "the encrypted file does not open" >&2; exit 1; }
  ;;
esac
