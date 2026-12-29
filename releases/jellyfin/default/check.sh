#!/bin/sh
# The first setup, a song uploaded in the file manager, and that song as a favorite in a library.
set -eu
url=$2
files=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-files-1"):3923/files
password=$(docker exec "$3-jellyfin-1" printenv FILES_PASSWORD)
song=$(mktemp)
trap 'rm -f "$song"' EXIT
python3 -c 'import sys, wave
with wave.open(sys.argv[1], "wb") as song:
    song.setparams((1, 2, 8000, 0, "NONE", ""))
    song.writeframes(bytes(32000))' "$song"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: MediaBrowser Client=\"Kept\", Device=\"Kept\", DeviceId=\"kept\", Version=\"1.0\"${token:+, Token=\"$token\"}" \
    -H "Content-Type: application/json" "$url/$path" "$@"
}
login() {
  token=$(api Users/AuthenticateByName --data '{"Username": "keeper", "Pw": "Kept-by-Deplo-2026"}' | jq -re .AccessToken) || { echo "cannot log in" >&2; exit 1; }
}
song() { api "Items?recursive=true&includeItemTypes=Audio" | jq -ce '.Items[] | select(.Name == "Kept song")'; }
case $1 in
seed)
  curl -fsS -m 30 -o /dev/null -H "PW: $password" "$files/" -F act=mkdir -F name=kept
  curl -fsS -m 30 -o /dev/null -H "PW: $password" -T "$song" "$files/kept/Kept%20song.wav"
  api Startup/User >/dev/null
  api Startup/User --data '{"Name": "keeper", "Password": "Kept-by-Deplo-2026"}'
  api Startup/Complete -X POST
  login
  api "Library/VirtualFolders?name=Kept%20library&collectionType=music&paths=%2Fmedia%2Fkept" --data '{}'
  api Library/Refresh -X POST
  for _ in $(seq 60); do
    id=$(song 2>/dev/null | jq -r .Id) && [ -n "$id" ] && break
    sleep 2
  done
  api "UserFavoriteItems/$id" -X POST >/dev/null
  ;;
verify)
  login
  api Library/VirtualFolders | jq -e 'any(.[]; .Name == "Kept library")' >/dev/null || { echo "the library is gone" >&2; exit 1; }
  item=$(song) || { echo "the song is gone from the library" >&2; exit 1; }
  echo "$item" | jq -e .UserData.IsFavorite >/dev/null || { echo "it is no longer a favorite" >&2; exit 1; }
  api "Audio/$(echo "$item" | jq -r .Id)/stream?static=true" | cmp -s - "$song" || { echo "the song does not play" >&2; exit 1; }
  curl -fsS -m 30 -H "PW: $password" "$files/kept/Kept%20song.wav" | cmp -s - "$song" || { echo "the file manager lost the song" >&2; exit 1; }
  ;;
esac
