#!/bin/sh
# An uploaded recording with a tag, notes and a summary. The key is not a real one: the transcription ends as failed.
set -eu
[ "$1" != inputs ] || { echo "OPENAI_API_KEY=kept-secret"; exit; }
url=$2
password=$(docker exec "$3-speakr-1" printenv ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
python3 -c 'import sys, wave
with wave.open(sys.argv[1], "wb") as sound:
    sound.setparams((1, 2, 8000, 0, "NONE", ""))
    sound.writeframes(bytes(32000))' "$work/kept.wav"
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/api/v1/$path" "$@"
}
csrf=$(web login | grep -o 'name="csrf_token"[^>]*value="[^"]*"' | head -n 1 | sed 's/.*value="//; s/"$//')
web login -o /dev/null --data-urlencode "csrf_token=$csrf" -d email=admin@example.com --data-urlencode "password=$password"
csrf=$(web "" -L | grep -o 'name="csrf-token"[^>]*content="[^"]*"' | head -n 1 | sed 's/.*content="//; s/"$//')
token=$(web api/tokens -H "X-CSRFToken: $csrf" -H "Content-Type: application/json" --data '{"name": "Kept"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
json="Content-Type: application/json"
case $1 in
seed)
  tag=$(api tags -H "$json" --data '{"name": "Kept tag"}' | jq -re '.id // .tag.id')
  id=$(api recordings/upload -F "file=@$work/kept.wav;type=audio/wav" -F "title=Kept recording" -F "tag_ids[0]=$tag" | jq -re .id)
  for _ in $(seq 60); do
    status=$(api "recordings/$id/status" | jq -r .status)
    case $status in FAILED | COMPLETED) break ;; esac
    sleep 3
  done
  [ "$status" = FAILED ] || { echo "the recording is still $status" >&2; exit 1; }
  api "recordings/$id" -X PATCH -H "$json" --data '{"title": "Kept recording"}' >/dev/null
  # It keeps the sound in another format: the notes hold the sum of what it kept.
  api "recordings/$id/audio" >"$work/sound"
  [ -s "$work/sound" ] || { echo "it kept no sound" >&2; exit 1; }
  api "recordings/$id/notes" -X PUT -H "$json" --data "{\"notes\": \"Kept notes $(sha256sum <"$work/sound" | cut -c1-64)\"}" >/dev/null
  api "recordings/$id/summary" -X PUT -H "$json" --data '{"summary": "Kept summary"}' >/dev/null
  ;;
verify)
  id=$(api recordings | jq -re '.recordings[] | select(.title == "Kept recording") | .id') || { echo "the recording is gone" >&2; exit 1; }
  api "recordings/$id" | jq -e '(.notes | startswith("Kept notes ")) and .summary == "Kept summary" and any(.tags[]; .name == "Kept tag")' >/dev/null || { echo "its notes are gone: $(api "recordings/$id")" >&2; exit 1; }
  [ "$(api "recordings/$id" | jq -r .notes)" = "Kept notes $(api "recordings/$id/audio" | sha256sum | cut -c1-64)" ] || { echo "its sound is gone" >&2; exit 1; }
  ;;
esac
