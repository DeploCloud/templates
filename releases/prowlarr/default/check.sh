#!/bin/sh
# The first account and an indexer with its API key, tagged with the app's own one. The app then uses the indexer's key on a server that only writes down what it hears.
set -eu
url=$2
container=$3-prowlarr-1
for _ in $(seq 30); do
  key=$(docker exec "$container" sed -n 's:.*<ApiKey>\(.*\)</ApiKey>.*:\1:p' /config/config.xml)
  [ -z "$key" ] || break
  sleep 1
done
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Api-Key: $key" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() { curl -sS -m 30 -o /dev/null -w '%{redirect_url}' -d username=keeper -d password=Kept-by-Deplo-2026 "$url/login" || true; }
case $1 in
seed)
  tag=$(api tag --data "{\"label\": \"kept-$key\"}" | jq -re .id)
  api indexer/schema | jq -ce --argjson tag "$tag" '[.[] | select(.implementation == "Newznab")][0] + {name: "Kept indexer", enable: false, appProfileId: 1, priority: 7, tags: [$tag]}
    | del(.presets) | .fields |= map(if .name == "baseUrl" then .value = "http://127.0.0.1:9797" elif .name == "apiKey" then .value = "Kept-by-Deplo-2026" else . end)' |
    api "indexer?forceSave=true" --data @- >/dev/null
  api config/host | jq '. + {authenticationMethod: "forms", authenticationRequired: "enabled", username: "keeper", password: "Kept-by-Deplo-2026", passwordConfirmation: "Kept-by-Deplo-2026"}' |
    api config/host/1 -X PUT --data @- >/dev/null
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
  indexer=$(api indexer | jq -ce --argjson tag "$tag" '.[] | select(.name == "Kept indexer" and .priority == 7 and .tags == [$tag])') || { echo "the indexer is gone" >&2; exit 1; }
  heard=$(mktemp)
  trap 'rm -f "$heard"' EXIT
  docker exec "$container" timeout 60 nc -l -p 9797 >"$heard" </dev/null &
  sleep 2
  echo "$indexer" | api indexer/test --data @- >/dev/null 2>&1 || true
  grep -q "apikey=Kept-by-Deplo-2026" "$heard" || { echo "the indexer lost its API key: $(cat "$heard")" >&2; exit 1; }
  ;;
esac
