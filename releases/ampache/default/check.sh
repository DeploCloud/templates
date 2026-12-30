#!/bin/sh
# A song in the music folder, its catalog, and a playlist that holds it, marked as a favorite, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-ampache-1" printenv AMPACHE_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 -c 'import sys, wave
with wave.open(sys.argv[1], "wb") as song:
    song.setparams((1, 2, 8000, 0, "NONE", ""))
    song.writeframes(bytes(32000))' "$work/Kept song.wav"
api() {
  action=$1
  shift
  curl -sS --fail-with-body -m 90 -H "X-Forwarded-Proto: https" "$url/server/json.server.php?action=$action&version=800000&auth=${auth:-}" "$@" || { echo "$action failed" >&2; return 1; }
}
ask() {
  api "$@" >"$work/answer"
  jq -ce 'select(.error == null)' "$work/answer" || { echo "$1: $(head -c 600 "$work/answer")" >&2; return 1; }
}
login() {
  now=$(date +%s)
  key=$(printf '%s' "$password" | sha256sum | cut -d ' ' -f 1)
  key=$(printf '%s%s' "$now" "$key" | sha256sum | cut -d ' ' -f 1)
  auth=
  auth=$(curl -sS -m 60 -H "X-Forwarded-Proto: https" "$url/server/json.server.php?action=handshake&user=admin&timestamp=$now&version=800000&auth=$key" | tee "$work/login" | jq -re .auth)
}
# The page answers before the first setup ends.
for _ in $(seq 40); do
  login 2>/dev/null && break
  sleep 3
done
[ -n "$auth" ] || { echo "cannot log in: $(head -c 600 "$work/login")" >&2; exit 1; }
case $1 in
seed)
  catalog=$(ask catalog_create --data-urlencode "name=Kept music" -d path=/media -d type=local -d media_type=music | jq -re '.id // .catalog[0].id')
  docker exec -i "$3-ampache-1" sh -c 'cat >"/media/Kept song.wav"' <"$work/Kept song.wav"
  ask catalog_action -d task=add_to_catalog -d "catalog=$catalog" >/dev/null
  song=$(ask songs | jq -re '.song[] | select(.title == "Kept song") | .id') || { echo "the catalog does not find the song: $(cat "$work/answer")" >&2; exit 1; }
  ask flag -d type=song -d "filter=$song" -d flag=1 >/dev/null
  list=$(ask playlist_create --data-urlencode "name=Kept playlist" -d type=private | jq -re '.id // .playlist[0].id')
  ask playlist_add -d "filter=$list" -d "id=$song" -d type=song >/dev/null
  ;;
verify)
  ask catalogs | jq -e 'any(.catalog[]; .name == "Kept music")' >/dev/null || { echo "the catalog is gone" >&2; exit 1; }
  list=$(ask playlists | jq -re '.playlist[] | select(.name | contains("Kept playlist")) | .id') || { echo "the playlist is gone" >&2; exit 1; }
  song=$(ask playlist_songs -d "filter=$list" | jq -re '.song[0] | select(.flag == true or .flag == 1) | .id') || { echo "the favorite song is gone from the playlist: $(cat "$work/answer")" >&2; exit 1; }
  # It sends the player to the song's own address.
  file=$(api download -G -d type=song -d "filter=$song" -d format=raw -o /dev/null -w '%{redirect_url}')
  curl -sS -m 60 -H "X-Forwarded-Proto: https" "$url/${file#*://*/}" -o "$work/got"
  cmp -s "$work/got" "$work/Kept song.wav" || { echo "the song does not play: $file, $(head -c 200 "$work/got" | tr -d '\0')" >&2; exit 1; }
  ;;
esac
