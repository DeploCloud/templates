#!/bin/sh
# An account with a subscription and a playlist, through the API the site uses. The API has a domain of its own, so
# this asks its container. The sign-up asks api.pwnedpasswords.com whether the password has leaked.
set -eu
[ "$(curl -fsS -m 30 "$2/" | grep -c '<div id="app">')" = 1 ] || { echo "the site does not answer" >&2; exit 1; }
url=http://$(docker inspect "$3-piped-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):8080
channel=UC_x5XG1OV2P6uZZ5FSM9Ttw
account='{"username": "keeper", "password": "Kept-by-Deplo-2026"}'
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: ${token:-}" -H "Content-Type: application/json" "$url/$path" "$@"
}
for _ in $(seq 60); do
  ! api healthcheck >/dev/null 2>&1 || break
  sleep 2
done
case $1 in
seed)
  token=$(api register --data "$account" | jq -re .token)
  api subscribe --data "{\"channelId\": \"$channel\"}" >/dev/null
  id=$(api user/playlists/create --data '{"name": "Kept playlist"}' | jq -re .playlistId)
  api user/playlists/description -X PATCH --data "{\"playlistId\": \"$id\", \"description\": \"Kept text\"}" >/dev/null
  ;;
verify)
  token=$(api login --data "$account" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
  api "subscribed?channelId=$channel" | jq -e .subscribed >/dev/null || { echo "the subscription is gone" >&2; exit 1; }
  api user/playlists | jq -e 'any(.[]; .name == "Kept playlist" and .shortDescription == "Kept text")' >/dev/null || { echo "the playlist is gone" >&2; exit 1; }
  ;;
esac
