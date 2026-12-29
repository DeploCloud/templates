#!/bin/sh
# What an owner puts in the app's folder: the settings it opens with and the vault they name. Vaults made in the app stay in the browser.
set -eu
url=$2
settings='{"settings": {"theme": "sd"}, "files": [{"storage": "webdav", "name": "Kept vault", "path": "https://app.example.com/kept.kdbx"}]}'
vault='A9mimmf7S7UBAAQAAhAAMcHy5r9xQ1C+WAUhavxa/w=='
case $1 in
seed)
  docker exec "$3-keeweb-1" sh -c 'printf %s "$1" >/config/www/kept.json; printf %s "$2" | base64 -d >/config/www/kept.kdbx' sh "$settings" "$vault"
  ;;
verify)
  curl -fsS -m 30 "$url/" | grep -q "<title>KeeWeb" || { echo "the page is not the app's" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/kept.json")" = "$settings" ] || { echo "the settings are gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/kept.kdbx" | base64 -w 0)" = "$vault" ] || { echo "the vault is gone" >&2; exit 1; }
  ;;
esac
