#!/bin/sh
# The first account, then a game with a save and a rating, in a collection, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -u keeper:Kept-by-Deplo-2026 "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  json users --data '{"username": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "role": "admin"}' >/dev/null
  platform=$(json platforms --data '{"fs_slug": "nes"}' | jq -re .id)
  upload=$(api roms/upload/start -X POST -H "x-upload-platform: $platform" -H "x-upload-filename: Kept Game.nes" -H "x-upload-total-size: 9" -H "x-upload-total-chunks: 1" | jq -re .upload_id)
  printf 'Kept game' | api "roms/upload/$upload" -X PUT -H "x-chunk-index: 0" -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null
  api "roms/upload/$upload/complete" -X POST
  scan=$(json tasks/scan --data "{\"platforms\": [$platform], \"apis\": []}" | jq -re .task_id)
  for _ in $(seq 40); do
    state=$(api "tasks/$scan" | jq -r .status)
    case $state in finished | failed) break ;; esac
    sleep 2
  done
  game=$(api "roms?platform_ids=$platform" | jq -re '.items[0].id') || { echo "no game after the scan: $state" >&2; exit 1; }
  json "roms/$game/props" -X PUT --data '{"rating": 7}' >/dev/null
  printf 'Kept save' | api "saves?rom_id=$game" -F "saveFile=@-;filename=kept.srm;type=application/octet-stream" >/dev/null
  collection=$(api collections -F "name=Kept collection" -F "description=Kept text" | jq -re .id)
  json "collections/$collection/roms" --data "{\"rom_ids\": [$game]}" >/dev/null
  ;;
verify)
  api users/me | jq -e '.username == "keeper"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  game=$(api collections | jq -re '.[] | select(.name == "Kept collection" and .description == "Kept text") | .rom_ids[0]') || { echo "the collection is gone" >&2; exit 1; }
  rom=$(api "roms/$game" | jq -ce 'select(.fs_name == "Kept Game.nes" and .rom_user.rating == 7)') || { echo "the game or its rating is gone" >&2; exit 1; }
  [ "$(api "roms/$game/content/Kept%20Game.nes")" = "Kept game" ] || { echo "the game lost its file" >&2; exit 1; }
  save=$(echo "$rom" | jq -re '.user_saves[0].id') || { echo "the save is gone" >&2; exit 1; }
  [ "$(api "saves/$save/content")" = "Kept save" ] || { echo "the save lost its file" >&2; exit 1; }
  ;;
esac
