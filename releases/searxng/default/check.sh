#!/bin/sh
# A setting its owner wrote in the settings file, read back from the running app.
set -eu
url=$2
name() { curl -fsS -m 30 "$url/config" | jq -r .instance_name; }
case $1 in
seed)
  # The app reads the file again when it is told to reload.
  docker exec "$3-searxng-1" sh -c 'printf "\ngeneral:\n  instance_name: Kept search\n" >>/etc/searxng/settings.yml && kill -HUP 1'
  for _ in $(seq 30); do
    [ "$(name 2>/dev/null)" != "Kept search" ] || break
    sleep 2
  done
  ;;
verify)
  [ "$(name)" = "Kept search" ] || { echo "the setting is gone" >&2; exit 1; }
  ;;
esac
