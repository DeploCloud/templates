#!/bin/sh
# A voice and a speech model of the user's own choice, downloaded from huggingface.co: one reads a text aloud, the other hears it.
set -eu
url=$2
key=$(docker exec "$3-speaches-1" printenv API_KEY)
voice=speaches-ai/piper-en_US-amy-low
ears=Systran/faster-whisper-tiny.en
api() {
  path=$1
  shift
  curl -fsS -m 200 -H "Authorization: Bearer $key" "$url/v1/$path" "$@"
}
speak() {
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  api audio/speech -H "Content-Type: application/json" -o "$file" \
    --data "{\"model\": \"$voice\", \"voice\": \"amy\", \"input\": \"The garden is full of yellow flowers.\", \"response_format\": \"wav\", \"sample_rate\": 16000}" || { echo "it does not speak" >&2; exit 1; }
  text=$(api audio/transcriptions -F "file=@$file;type=audio/wav;filename=kept.wav" -F "model=$ears" | jq -re .text) || { echo "it does not hear" >&2; exit 1; }
  echo "$text" | grep -qi "yellow flowers" || { echo "it heard: $text" >&2; exit 1; }
}
case $1 in
seed)
  # The app fails when it downloads two models at once, and at first it gets its own two.
  for _ in $(seq 40); do
    [ "$(docker inspect -f '{{.State.Status}}' "$3-speaches-models-init-1")" != exited ] || break
    sleep 3
  done
  api "models/$voice" -X POST >/dev/null
  api "models/$ears" -X POST >/dev/null
  speak
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/v1/models")" = 403 ] || { echo "it works without the key" >&2; exit 1; }
  models=$(api models | jq -r '.data[].id')
  for model in "$voice" "$ears"; do
    echo "$models" | grep -qxF "$model" || { echo "the model $model is gone" >&2; exit 1; }
  done
  speak
  ;;
esac
