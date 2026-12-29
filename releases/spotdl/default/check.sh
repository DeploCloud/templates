#!/bin/sh
# A finished song, which the app hands back only to who signs in.
set -eu
url=$2
password=$(docker exec "$3-sign-in-1" printenv ADMIN_PASSWORD)
get() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/$path" "$@"
}
case $1 in
seed)
  # What a finished download leaves, without asking the outside services for a song.
  docker exec "$3-spotdl-1" ffmpeg -loglevel error -f lavfi -i sine=duration=2 -metadata title="Kept song" -metadata artist=Keeper "/music/Keeper - Kept song.mp3"
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "it does not ask for the password" >&2; exit 1; }
  get "api/connect?client_id=kept" >/dev/null || { echo "cannot sign in" >&2; exit 1; }
  get "api/download/file?client_id=kept&file=%2Fmusic%2FKeeper%20-%20Kept%20song.mp3" | grep -aq "Kept song" || { echo "the song is gone" >&2; exit 1; }
  ;;
esac
