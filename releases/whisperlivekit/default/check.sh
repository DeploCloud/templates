#!/bin/sh
# A second, tiny model next to the app's own one, downloaded with the app's own command from Hugging Face. It keeps no
# recordings and no texts: the models are all there is, and a short speech proves that they work.
set -eu
url=$2
app=$3-whisperlivekit-1
case $1 in
seed)
  docker exec "$app" wlk pull tiny >&2
  ;;
verify)
  docker exec "$app" wlk models | grep -E '^ +tiny ' | grep -q pulled || { echo "the model is gone: $(docker exec "$app" wlk models)" >&2; exit 1; }
  speech=$(mktemp)
  trap 'rm -f "$speech"' EXIT
  # The sample the app itself warms up with.
  docker exec "$app" cat /tmp/whisper_warmup_jfk.wav >"$speech"
  text=$(curl -fsS -m 200 -F "file=@$speech;type=audio/wav;filename=kept.wav" "$url/v1/audio/transcriptions" | jq -re .text)
  echo "$text" | grep -qi "country" || { echo "it does not understand speech: $text" >&2; exit 1; }
  ;;
esac
