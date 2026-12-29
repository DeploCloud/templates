#!/bin/sh
# An uploaded song, marked as a favorite, in a playlist with a cover, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-koel-1" printenv ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 -c 'import sys, wave
with wave.open(sys.argv[1], "wb") as song:
    song.setparams((1, 2, 8000, 0, "NONE", ""))
    song.writeframes(bytes(32000))' "$work/Kept song.wav"
cover=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
get() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  get "api/$path" -H "Accept: application/json" -H "Authorization: Bearer ${token:-}" "$@"
}
token=$(jq -n --arg password "$password" '{email: "admin@koel.dev", $password}' | api me -H "Content-Type: application/json" --data @- | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api upload -F "file=@$work/Kept song.wav;type=audio/wav" >"$work/answer"
  song=$(jq -re .song.id "$work/answer") || { echo "no song: $(cat "$work/answer")" >&2; exit 1; }
  api favorites/toggle -d type=playable -d "id=$song" >/dev/null
  api playlists -H "Content-Type: application/json" --data "{\"name\": \"Kept playlist\", \"description\": \"Kept text\", \"songs\": [\"$song\"], \"cover\": \"data:image/png;base64,$cover\"}" >/dev/null
  ;;
verify)
  list=$(api playlists | jq -ce '(.data? // .)[] | select(.name == "Kept playlist" and .description == "Kept text")') || { echo "the playlist is gone" >&2; exit 1; }
  song=$(api "playlists/$(echo "$list" | jq -r .id)/songs" | jq -re '(.data? // .)[] | select(.title == "Kept song" and .favorite) | .id') || { echo "the favorite song is gone from the playlist" >&2; exit 1; }
  file=$(api "songs/$song/download-url" | jq -re .url)
  get "${file#*://*/}" | cmp -s - "$work/Kept song.wav" || { echo "the song lost its file" >&2; exit 1; }
  image=$(echo "$list" | jq -re .cover)
  [ "$(get "${image#*://*/}" -o /dev/null -w '%{content_type}' | cut -d / -f 1)" = image ] || { echo "the cover is gone" >&2; exit 1; }
  api "search/songs?q=Kept" | jq -e 'any((.data? // .)[]; .title == "Kept song")' >/dev/null || { echo "the search does not find the song" >&2; exit 1; }
  ;;
esac
