#!/bin/sh
# The first account, then a movie with its file, tagged with the app's own API key. The movie comes from the app's metadata service.
set -eu
url=$2
container=$3-radarr-1
key=$(docker exec "$container" sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' /config/config.xml)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Api-Key: $key" -H "Content-Type: application/json" "$url/api/v3/$path" "$@"
}
file="Big Buck Bunny (2008)/Big Buck Bunny (2008) Bluray-1080p.mkv"
case $1 in
seed)
  api config/host | jq '. + {authenticationMethod: "forms", authenticationRequired: "enabled", username: "keeper", password: "Kept-by-Deplo-2026", passwordConfirmation: "Kept-by-Deplo-2026"}' |
    api config/host/1 -X PUT --data @- >/dev/null
  api rootfolder --data '{"path": "/movies"}' >/dev/null
  tag=$(api tag --data "{\"label\": \"kept-$key\"}" | jq -re .id)
  movie=$(api movie --data "{\"title\": \"Big Buck Bunny\", \"tmdbId\": 10378, \"qualityProfileId\": 1, \"rootFolderPath\": \"/movies\", \"monitored\": true, \"tags\": [$tag], \"addOptions\": {\"searchForMovie\": false}}" | jq -re .id)
  docker exec -u abc "$container" sh -c 'mkdir -p "/movies/${1%/*}" && echo "Kept movie" >"/movies/$1"' sh "$file"
  for _ in $(seq 20); do
    api command --data "{\"name\": \"RescanMovie\", \"movieId\": $movie}" >/dev/null
    sleep 3
    ! api "movie/$movie" | jq -e .hasFile >/dev/null || exit 0
  done
  echo "the movie does not get its file" >&2
  exit 1
  ;;
verify)
  login=$(curl -sS -m 30 -o /dev/null -w '%{redirect_url}' -d username=keeper -d password=Kept-by-Deplo-2026 "$url/login")
  [ "$login" = "$url/" ] || { echo "cannot log in: $login" >&2; exit 1; }
  tag=$(api tag | jq -re --arg label "kept-$key" '.[] | select(.label == $label) | .id') || { echo "the tag with the API key is gone" >&2; exit 1; }
  api rootfolder | jq -e 'any(.[]; .path == "/movies" and .accessible)' >/dev/null || { echo "the movies folder is gone" >&2; exit 1; }
  api movie | jq -e --argjson tag "$tag" --arg path "/movies/$file" 'any(.[]; .tmdbId == 10378 and .tags == [$tag] and .hasFile and .movieFile.path == $path)' >/dev/null ||
    { echo "the movie is gone or lost its file" >&2; exit 1; }
  [ "$(docker exec "$container" cat "/movies/$file")" = "Kept movie" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
