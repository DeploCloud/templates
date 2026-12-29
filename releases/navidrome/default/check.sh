#!/bin/sh
# The first account, a song uploaded in the file manager, and a playlist that holds it, marked as a favorite.
set -eu
url=$2
files=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-files-1"):3923/files
password=$(docker exec "$3-navidrome-1" printenv FILES_PASSWORD)
song=$(mktemp)
trap 'rm -f "$song"' EXIT
python3 -c 'import sys, wave
with wave.open(sys.argv[1], "wb") as song:
    song.setparams((1, 2, 8000, 0, "NONE", ""))
    song.writeframes(bytes(32000))' "$song"
api() {
  path=$1
  shift
  curl -fsS -m 60 -G "$url/rest/$path" -d u=keeper -d p=Kept-by-Deplo-2026 -d v=1.16.1 -d c=kept -d f=json "$@"
}
ask() { api "$@" | jq -ce '."subsonic-response" | select(.status == "ok")'; }
song() { ask search3 --data-urlencode "query=Kept song" | jq -ce '.searchResult3.song[]? | select(.title == "Kept song")'; }
case $1 in
seed)
  curl -fsS -m 30 -o /dev/null -H "PW: $password" -T "$song" "$files/Kept%20song.wav"
  curl -fsS -m 30 -o /dev/null "$url/auth/createAdmin" -H "Content-Type: application/json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}'
  ask startScan >/dev/null
  for _ in $(seq 60); do
    id=$(song 2>/dev/null | jq -r .id) && [ -n "$id" ] && break
    sleep 2
  done
  ask star -d "id=$id" >/dev/null
  ask createPlaylist --data-urlencode "name=Kept playlist" -d "songId=$id" >/dev/null
  ;;
verify)
  ask ping >/dev/null || { echo "cannot log in" >&2; exit 1; }
  list=$(ask getPlaylists | jq -re '.playlists.playlist[]? | select(.name == "Kept playlist") | .id') || { echo "the playlist is gone" >&2; exit 1; }
  id=$(ask getPlaylist -d "id=$list" | jq -re '.playlist.entry[]? | select(.title == "Kept song" and .starred) | .id') || { echo "the favorite song is gone from the playlist" >&2; exit 1; }
  api stream -d "id=$id" -d format=raw | cmp -s - "$song" || { echo "the song does not play" >&2; exit 1; }
  curl -fsS -m 30 -H "PW: $password" "$files/Kept%20song.wav" | cmp -s - "$song" || { echo "the file manager lost the song" >&2; exit 1; }
  ;;
esac
