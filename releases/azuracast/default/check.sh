#!/bin/sh
# The first setup, a station with a song in a playlist, a background picture and an API key, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
web() {
  path=$1
  shift
  curl -fsS -m 90 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
api() { path=$1; shift; web "api/$path" -H "X-API-Key: ${key:-}" -H "Content-Type: application/json" "$@"; }
token() { web "$1" -L | tr -d '\\' | sed -n "s/.*\"$2\": *\"\([^\"]*\)\".*/\1/p" | head -n 1; }
# Some seconds of silence with a title, always the same file.
song() {
  python3 -c '
import struct, sys
tag = b"".join(name + struct.pack(">I2x", len(text) + 1) + b"\0" + text for name, text in ((b"TIT2", b"Kept song"), (b"TPE1", b"Keeper")))
sys.stdout.buffer.write(b"ID3\x03\0\0\0\0" + bytes([len(tag) >> 7, len(tag) & 127]) + tag + (b"\xff\xfb\x90\x00" + bytes(413)) * 400)'
}
case $1 in
seed)
  csrf=$(token setup/register csrf)
  web setup/register -o /dev/null --data-urlencode "csrf=$csrf" -d username=keeper@example.com -d password=Kept-by-Deplo-2026
  csrf=$(token setup/station apiCsrf)
  [ -n "$csrf" ] || { echo "the setup fails: $(web setup/station -L | tail -c 3000)" >&2; exit 1; }
  key=$(web api/frontend/account/api-keys -H "X-API-CSRF: $csrf" -H "Content-Type: application/json" --data '{"comment": "Kept key"}' | jq -re .key)
  rm "$work/jar" && touch "$work/jar"
  # The key is shown only once: the station's text keeps it for later.
  station=$(api admin/stations --data "{\"name\": \"Kept radio\", \"short_name\": \"kept_radio\", \"description\": \"$key\", \"is_enabled\": true, \"enable_public_page\": true, \"timezone\": \"UTC\", \"frontend_type\": \"icecast\", \"backend_type\": \"liquidsoap\"}" | jq -re .id)
  api admin/settings/general -X PUT --data '{"instance_name": "Kept site"}' >/dev/null
  list=$(api "station/$station/playlists" --data '{"name": "Kept list", "is_enabled": true, "type": "default", "source": "songs", "order": "shuffle", "weight": 3}' | jq -re .id)
  song | base64 -w 0 | jq -Rc '{path: "kept.mp3", file: .}' | api "station/$station/files" --data @- >/dev/null
  api "station/$station/files/batch" -X PUT --data "{\"do\": \"playlist\", \"playlists\": [$list], \"files\": [\"kept.mp3\"], \"dirs\": [], \"currentDirectory\": \"\"}" >/dev/null
  python3 -c '
import struct, sys, zlib
def chunk(kind, data): return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
sys.stdout.buffer.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 64, 64, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + b"\x28\x78\xc8" * 64) * 64)) + chunk(b"IEND", b""))' >"$work/kept.png"
  web api/admin/custom_assets/background -H "X-API-Key: $key" -o /dev/null -F "file=@$work/kept.png;type=image/png"
  ;;
verify)
  home=$(web login -o /dev/null -w '%{redirect_url}' -d username=keeper@example.com -d password=Kept-by-Deplo-2026)
  case $home in */login* | */setup* | "") echo "cannot log in: $home" >&2; exit 1 ;; esac
  station=$(web api/admin/stations | jq -ce '[.[] | select(.name == "Kept radio")][0] | values') || { echo "the station is gone" >&2; exit 1; }
  rm "$work/jar" && touch "$work/jar"
  key=$(echo "$station" | jq -r .description)
  station=$(echo "$station" | jq -r .id)
  [ "$(api admin/settings | jq -r .instance_name)" = "Kept site" ] || { echo "the key or the settings are gone" >&2; exit 1; }
  files=$(api "station/$station/files")
  echo "$files" | jq -e 'any(.[]; .title == "Kept song" and .artist == "Keeper" and any(.playlists[]; .name == "Kept list"))' >/dev/null || { echo "the song or its playlist is gone: $files" >&2; exit 1; }
  api "station/$station/files/download?file=kept.mp3" -o "$work/kept.mp3"
  song | cmp -s - "$work/kept.mp3" || { echo "the song lost its file" >&2; exit 1; }
  picture=$(api admin/custom_assets/background | jq -e 'select(.is_uploaded)' | jq -r .url) || { echo "the background picture is gone" >&2; exit 1; }
  web "$(echo "$picture" | sed 's|^https*://[^/]*||; s|^/||')" -o "$work/picture" || { echo "the background picture lost its file: $picture" >&2; exit 1; }
  ;;
esac
