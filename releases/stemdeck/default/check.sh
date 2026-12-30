#!/bin/sh
# A song split into its parts, renamed and marked, in a list with a cue point, through the app's own API behind its password.
# The first split downloads the model from where the app gets it.
set -eu
url=$2
password=$(docker exec "$3-stemdeck-auth-1" printenv ADMIN_PASSWORD)
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/api/jobs")" = 401 ] || { echo "it opens without the password" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/api/$path" "$@"
}
send() { path=$1; shift; api "$path" -H "Content-Type: application/json" "$@"; }
job() { api jobs | jq -ce '[.. | objects | select(.title? == "Kept song" and has("status"))][0] | values'; }
case $1 in
seed)
  python3 - "$work/song.wav" <<'PY'
import math, struct, sys, wave
with wave.open(sys.argv[1], "wb") as song:
    song.setparams((2, 2, 44100, 0, "NONE", ""))
    for i in range(44100 * 8):
        beat = i % 22050
        bass = math.sin(2 * math.pi * 110 * i / 44100)
        kick = math.sin(2 * math.pi * 60 * beat / 44100) * math.exp(-beat / 3000)
        song.writeframesraw(struct.pack("<2h", *[int(9000 * (bass + kick))] * 2))
PY
  id=$(api jobs -F "file=@$work/song.wav;type=audio/wav" -F 'stems=["bass", "drums"]' | jq -re .job_id)
  for _ in $(seq 85); do
    sleep 3
    state=$(api "jobs/$id")
    case $(echo "$state" | jq -r .status) in done) break ;; error | failed | cancelled) break ;; esac
  done
  echo "$state" | jq -e '.status == "done"' >/dev/null || { echo "the song is not split: $state" >&2; exit 1; }
  send "jobs/$id/title" -X PATCH --data '{"title": "Kept song"}' >/dev/null
  send "jobs/$id/favorite" -X PUT --data '{"favorite": true}' >/dev/null
  list=$(send dj/crates --data '{"name": "Kept list"}' | jq -re .id)
  send "dj/crates/$list/songs" --data "{\"job_id\": \"$id\"}" >/dev/null
  send "dj/cues/$id" -X PUT --data '{"cues": [1.5, 4]}' >/dev/null
  send settings --data '{"playlist_max_items": 7}' >/dev/null
  ;;
verify)
  state=$(job) || { echo "the song is gone: $(api jobs)" >&2; exit 1; }
  echo "$state" | jq -e '.status == "done" and .favorite' >/dev/null || { echo "the song lost its state: $state" >&2; exit 1; }
  id=$(echo "$state" | jq -r .job_id)
  for part in bass drums; do
    api "jobs/$id/stems/$part.mp3" -o "$work/$part.mp3" || { echo "the $part part is gone" >&2; exit 1; }
    [ "$(wc -c <"$work/$part.mp3")" -gt 10000 ] || { echo "the $part part is empty" >&2; exit 1; }
  done
  api dj/crates | jq -e --arg id "$id" 'any(.crates[]; .name == "Kept list" and (.songs | tostring | contains($id)))' >/dev/null || { echo "the list is gone: $(api dj/crates)" >&2; exit 1; }
  api "dj/cues/$id" | jq -e '.cues == [1.5, 4]' >/dev/null || { echo "the cue points are gone" >&2; exit 1; }
  api settings | jq -e '.playlist_max_items == 7' >/dev/null || { echo "the settings are gone: $(api settings)" >&2; exit 1; }
  ;;
esac
