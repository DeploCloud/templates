#!/bin/sh
# The first account, then a series with an episode's file, tagged with the app's own API key. The series comes from the app's metadata service.
set -eu
url=$2
container=$3-sonarr-1
key=$(docker exec "$container" sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' /config/config.xml)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Api-Key: $key" -H "Content-Type: application/json" "$url/api/v3/$path" "$@"
}
file="Pioneer One/Season 01/Pioneer One - S01E02 - The Man From Mars WEBDL-1080p.mkv"
login() { curl -sS -m 30 -o /dev/null -w '%{redirect_url}' -d username=keeper -d password=Kept-by-Deplo-2026 "$url/login" || true; }
episodes() { api "episodefile?seriesId=$1" | jq -e --arg path "/tv/$file" 'any(.[]; .path == $path)' >/dev/null; }
case $1 in
seed)
  api config/host | jq '. + {authenticationMethod: "forms", authenticationRequired: "enabled", username: "keeper", password: "Kept-by-Deplo-2026", passwordConfirmation: "Kept-by-Deplo-2026"}' |
    api config/host/1 -X PUT --data @- >/dev/null
  api rootfolder --data '{"path": "/tv"}' >/dev/null
  tag=$(api tag --data "{\"label\": \"kept-$key\"}" | jq -re .id)
  series=$(api series --data "{\"title\": \"Pioneer One\", \"tvdbId\": 170551, \"qualityProfileId\": 1, \"rootFolderPath\": \"/tv\", \"monitored\": true, \"seasonFolder\": true, \"tags\": [$tag], \"addOptions\": {\"searchForMissingEpisodes\": false}}" | jq -re .id)
  docker exec -u abc "$container" sh -c 'mkdir -p "/tv/${1%/*}" && echo "Kept episode" >"/tv/$1"' sh "$file"
  for _ in $(seq 20); do
    api command --data "{\"name\": \"RescanSeries\", \"seriesId\": $series}" >/dev/null
    sleep 3
    ! episodes "$series" || break
  done
  episodes "$series" || { echo "the episode does not get its file" >&2; exit 1; }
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
  api rootfolder | jq -e 'any(.[]; .path == "/tv" and .accessible)' >/dev/null || { echo "the series folder is gone" >&2; exit 1; }
  series=$(api series | jq -re --argjson tag "$tag" '.[] | select(.tvdbId == 170551 and .tags == [$tag]) | .id') || { echo "the series is gone" >&2; exit 1; }
  episodes "$series" || { echo "the episode lost its file" >&2; exit 1; }
  [ "$(docker exec "$container" cat "/tv/$file")" = "Kept episode" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
