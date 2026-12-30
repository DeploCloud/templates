#!/bin/sh
# A second, tiny model next to the app's own one, downloaded from huggingface.co by the app's own code, as ASR_MODEL=tiny
# does. It keeps no recordings and no texts: the models are all there is, and a short speech from github.com proves that they work.
set -eu
url=$2
app=$3-whisper-asr-webservice-1
tiny() { docker exec -i -e ASR_MODEL=tiny "$@"; }
case $1 in
seed)
  tiny "$app" /app/.venv/bin/python3 -c 'from app import service
with service.asr_model.loaded_model(): pass' >&2
  ;;
verify)
  speech=$(mktemp)
  trap 'rm -f "$speech"' EXIT
  curl -fsSL -m 60 -o "$speech" https://raw.githubusercontent.com/openai/whisper/v20240930/tests/jfk.flac
  text=$(tiny -e HF_HUB_OFFLINE=1 "$app" /app/.venv/bin/python3 -c 'import io, sys
from app import service, utils
audio = utils.load_audio(io.BytesIO(sys.stdin.buffer.read()))
print(service.asr_model.transcribe(audio, "transcribe", "en", None, False, False, {})["text"])' <"$speech") || { echo "the model is gone" >&2; exit 1; }
  echo "$text" | grep -qi country || { echo "the model does not understand speech: $text" >&2; exit 1; }
  ask() { curl -sS -m 200 -F "file=@$speech;type=audio/flac;filename=kept.flac" -F model=whisper-1 "$url/v1/audio/transcriptions" "$@"; }
  [ "$(ask -o /dev/null -w '%{http_code}')" = 401 ] || { echo "it works without a key" >&2; exit 1; }
  text=$(ask -H "X-API-Key: $(docker exec "$app" printenv API_KEY)")
  echo "$text" | jq -e '.text | test("country"; "i")' >/dev/null || { echo "it does not understand speech: $text" >&2; exit 1; }
  ;;
esac
