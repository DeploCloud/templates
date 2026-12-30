#!/bin/sh
# The first account, then an artist with the file of a track, tagged with the app's own API key. The artist comes from the
# app's metadata service.
set -eu
url=$2
container=$3-lidarr-1
key=$(docker exec "$container" sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' /config/config.xml)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Api-Key: $key" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() { curl -sS -m 30 -o /dev/null -w '%{redirect_url}' -d username=keeper -d password=Kept-by-Deplo-2026 "$url/login" || true; }
# Some seconds of silence, always the same file.
song() { python3 -c 'import sys; sys.stdout.buffer.write((b"\xff\xfb\x90\x00" + bytes(413)) * 400)'; }
artist=37318ac7-ecd9-4be6-b6ab-006a68cdc8ac
case $1 in
seed)
  api config/host | jq '. + {authenticationMethod: "forms", authenticationRequired: "enabled", username: "keeper", password: "Kept-by-Deplo-2026", passwordConfirmation: "Kept-by-Deplo-2026"}' |
    api config/host/1 -X PUT --data @- >/dev/null
  tag=$(api tag --data "{\"label\": \"kept-$key\"}" | jq -re .id)
  # Singles too, which this artist has.
  api metadataprofile/1 | jq '.primaryAlbumTypes[].allowed = true' | api metadataprofile/1 -X PUT --data @- >/dev/null
  api rootfolder --data '{"name": "Kept music", "path": "/data/music", "defaultMetadataProfileId": 1, "defaultQualityProfileId": 1, "defaultMonitorOption": "all", "defaultNewItemMonitorOption": "all", "defaultTags": []}' >/dev/null
  id=$(api artist --data "{\"artistName\": \"Pioneer\", \"foreignArtistId\": \"$artist\", \"qualityProfileId\": 1, \"metadataProfileId\": 1, \"rootFolderPath\": \"/data/music\", \"monitored\": true, \"tags\": [$tag], \"addOptions\": {\"monitor\": \"all\", \"searchForMissingAlbums\": false}}" | jq -re .id)
  for _ in $(seq 30); do
    sleep 3
    track=$(api "track?artistId=$id" | jq -ce '.[0] | values') && break || track=
  done
  [ -n "$track" ] || { echo "the artist gets no tracks: $(api "album?artistId=$id")" >&2; exit 1; }
  release=$(api "album?artistId=$id" | jq -re --argjson track "$track" '.[] | select(.id == $track.albumId) | .releases[] | select(.monitored) | .id')
  song | docker exec -i -u abc "$container" sh -c 'cat >/data/kept.mp3'
  echo "$track" | jq -c --argjson artist "$id" --argjson release "$release" '{name: "ManualImport", importMode: "move", replaceExistingFiles: false, files: [{path: "/data/kept.mp3", artistId: $artist, albumId, albumReleaseId: $release, trackIds: [.id], quality: {quality: {id: 1, name: "MP3-128"}, revision: {version: 1, real: 0}}, disableReleaseSwitching: true}]}' |
    api command --data @- >/dev/null
  for _ in $(seq 20); do
    sleep 3
    ! api "trackfile?artistId=$id" | jq -e 'length == 1' >/dev/null || break
  done
  api "trackfile?artistId=$id" | jq -e 'length == 1' >/dev/null || { echo "the track does not get its file: $(api command)" >&2; exit 1; }
  # It asks for the password only after a restart.
  api system/restart -X POST >/dev/null
  for _ in $(seq 40); do
    sleep 2
    [ "$(login)" != "$url/" ] || exit 0
  done
  echo "cannot log in after the restart: $(login)" >&2
  exit 1
  ;;
verify)
  [ "$(login)" = "$url/" ] || { echo "cannot log in: $(login)" >&2; exit 1; }
  tag=$(api tag | jq -re --arg label "kept-$key" '.[] | select(.label == $label) | .id') || { echo "the tag with the API key is gone" >&2; exit 1; }
  api rootfolder | jq -e 'any(.[]; .path == "/data/music" and .accessible)' >/dev/null || { echo "the music folder is gone" >&2; exit 1; }
  id=$(api artist | jq -re --arg artist "$artist" --argjson tag "$tag" '.[] | select(.foreignArtistId == $artist and .tags == [$tag]) | .id') || { echo "the artist is gone" >&2; exit 1; }
  file=$(api "trackfile?artistId=$id" | jq -re '.[0].path') || { echo "the track lost its file" >&2; exit 1; }
  whole=$(song | sha256sum)
  [ "$(docker exec "$container" cat "$file" | sha256sum)" = "$whole" ] || { echo "the file lost its content: $file" >&2; exit 1; }
  ;;
esac
