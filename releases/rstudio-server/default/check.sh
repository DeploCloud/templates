#!/bin/sh
# A file in the home folder, opened signed in on the web, and an installed package that R still loads.
set -eu
url=$2
app=$3-rstudio-server-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -sS -m 60 -b "$work/jar" -c "$work/jar" "$url/$path" "$@"
}
login() {
  web auth-sign-in -o /dev/null
  csrf=$(awk '$6 == "rs-csrf-token" { print $7 }' "$work/jar")
  sealed=$(web auth-public-key | PASSWORD=$(docker exec "$app" printenv PASSWORD) python3 -c '
import base64, os, sys
exponent, modulus = (int(part, 16) for part in sys.stdin.read().split(":"))
size = (modulus.bit_length() + 7) // 8
text = b"rstudio\n" + os.environ["PASSWORD"].encode()
padding = bytes(byte % 255 + 1 for byte in os.urandom(size - 3 - len(text)))
block = b"\0\2" + padding + b"\0" + text
print(base64.b64encode(pow(int.from_bytes(block, "big"), exponent, modulus).to_bytes(size, "big")).decode())')
  web auth-do-sign-in -o /dev/null --data-urlencode "v=$sealed" -d persist=0 -d appUri= -d clientPath=/auth-sign-in -d "rs-csrf-token=$csrf"
  grep -q '[[:space:]]user-id[[:space:]]' "$work/jar"
}
# A user signs in once in five seconds.
login || { sleep 6; login; } || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  docker exec -u rstudio "$app" sh -ec '
    echo "Kept text" >/home/rstudio/kept.txt
    package=$(mktemp -d)/kept
    mkdir -p "$package/R"
    printf "Package: kept\nVersion: 1.0\nTitle: Kept\nDescription: Kept.\nLicense: MIT\n" >"$package/DESCRIPTION"
    echo "export(kept)" >"$package/NAMESPACE"
    echo "kept <- function() cat(\"Kept package\")" >"$package/R/kept.R"
    R CMD INSTALL --library=/usr/local/lib/R/site-library "$package" >/dev/null 2>&1'
  ;;
verify)
  for _ in $(seq 20); do
    [ "$(web files/kept.txt)" != "Kept text" ] || break
    sleep 2
  done
  [ "$(web files/kept.txt)" = "Kept text" ] || { echo "the file is gone: $(web files/kept.txt -i | head -c 300)" >&2; exit 1; }
  [ "$(docker exec -u rstudio "$app" Rscript -e 'kept::kept()')" = "Kept package" ] || { echo "the package is gone" >&2; exit 1; }
  ;;
esac
