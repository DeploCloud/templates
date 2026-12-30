#!/bin/sh
# A voice model downloaded on the Models page, from huggingface.co, and a text it reads aloud.
set -eu
url=$2
password=$(docker exec "$3-audio-cpp-gateway-1" printenv AUDIOCPP_PASSWORD)
package=pocket_tts_small_english_18m_refl_f32
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 120 -u "admin:$password" -H "Content-Type: application/json" "$url/v1/$path" "$@"
}
speak() {
  answer=$(api models/load --data "{\"id\": \"kept\", \"package_id\": \"$package\", \"task\": \"tts\"}") || { echo "the voice does not load: $answer" >&2; return 1; }
  api audio/speech --data '{"model": "kept", "voice": "alba", "input": "This voice is kept by Deplo."}' -o "$work/kept.wav" || { echo "it does not speak: $(head -c 500 "$work/kept.wav")" >&2; return 1; }
  [ "$(head -c 4 "$work/kept.wav")" = RIFF ] && [ "$(tail -c +45 "$work/kept.wav" | tr -d '\000' | wc -c)" -gt 20000 ] || { echo "it says nothing" >&2; return 1; }
}
case $1 in
seed)
  api ui/models/install --data "{\"id\": \"$package\"}" >/dev/null
  for _ in $(seq 120); do
    job=$(api "ui/models/install-status?id=$package")
    case $(echo "$job" | jq -r .state) in complete) break ;; failed | cancelled) echo "cannot download the voice: $job" >&2; exit 1 ;; esac
    sleep 2
  done
  speak || { echo "$job" >&2; exit 1; }
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/v1/models")" = 401 ] || { echo "it works without a password" >&2; exit 1; }
  speak || { echo "the voice model is gone" >&2; exit 1; }
  ;;
esac
