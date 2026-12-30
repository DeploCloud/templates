#!/bin/sh
# Two secrets, encrypted as the page does, one of them for a single visit, through the app's own API.
set -eu
url=$2
memory=$3-yopass-memcached-1
GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
crypt() { gpg --batch --quiet --pinentry-mode loopback --passphrase Kept-by-Deplo-2026 "$@"; }
create() {
  printf 'Kept text' | crypt --armor --symmetric | jq -Rs --argjson once "$1" '{message: ., expiration: 604800, one_time: $once}' |
    curl -fsS -m 30 "$url/create/secret" -H "Content-Type: application/json" --data-binary @- | jq -re .message
}
case $1 in
seed)
  links="$(create false) $(create true)"
  # Only its link leads to a secret, and the user has it: here it waits next to them.
  docker exec "$memory" sh -c 'echo "$1" >/home/memcache/links' sh "$links"
  ;;
verify)
  links=$(docker exec "$memory" cat /home/memcache/links) || { echo "the links are gone" >&2; exit 1; }
  text=$(curl -fsS -m 30 "$url/secret/${links% *}" | jq -r .message | crypt --decrypt) || { echo "the secret is gone" >&2; exit 1; }
  [ "$text" = "Kept text" ] || { echo "the secret lost its text: $text" >&2; exit 1; }
  status=$(curl -fsS -m 30 "$url/secret/${links#* }/status") || { echo "the secret for a single visit is gone" >&2; exit 1; }
  echo "$status" | jq -e '.one_time // .oneTime' >/dev/null || { echo "it no longer opens only once: $status" >&2; exit 1; }
  ;;
esac
