#!/bin/sh
# It keeps nothing: it reads a text aloud to whoever has the generated password, and to nobody else.
set -eu
url=$2
password=$(docker exec "$3-kokoro-auth-1" printenv ADMIN_PASSWORD)
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/v1/audio/voices")" = 401 ] || { echo "it works without a password" >&2; exit 1; }
curl -fsSL -m 30 -u "admin:$password" "$url/" | grep -qi "kokoro" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 30 -u "admin:$password" "$url/v1/audio/voices" | grep -q af_heart || { echo "it has no voices" >&2; exit 1; }
sound=$(mktemp)
trap 'rm -f "$sound"' EXIT
curl -fsS -m 200 -u "admin:$password" "$url/v1/audio/speech" -H "Content-Type: application/json" -o "$sound" \
  --data '{"model": "kokoro", "voice": "af_heart", "input": "This text is kept by Deplo.", "response_format": "wav", "stream": false}'
# 24000 samples a second, two bytes each: at least one second of sound.
[ "$(head -c 4 "$sound")" = RIFF ] && [ "$(wc -c <"$sound")" -gt 48000 ] || { echo "it does not speak" >&2; exit 1; }
[ "$(tail -c +45 "$sound" | tr -d '\000' | head -c 1000 | wc -c)" = 1000 ] || { echo "the sound is silent" >&2; exit 1; }
