#!/bin/sh
# An account, its project with an image, and another registry with its password, through the app's own API.
set -eu
url=$2
admin=admin:$(docker exec "$3-harbor-core-1" printenv HARBOR_ADMIN_PASSWORD)
keeper=keeper:Kept-by-Deplo-2026
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "$user" -H "Content-Type: application/json" "$url/api/v2.0/$path" "$@"
}
image() {
  path=$1
  shift
  curl -fsS -m 60 -u "$keeper" "$url/v2/kept/app/$path" "$@"
}
push() {
  digest=sha256:$(printf '%s' "$1" | sha256sum | cut -d ' ' -f 1)
  where=$(image blobs/uploads/ -X POST -o /dev/null -D - | tr -d '\r' | sed -n 's/^[Ll]ocation: //p')
  image "${where#*/v2/kept/app/}&digest=$digest" -X PUT -H "Content-Type: application/octet-stream" --data-binary "$1"
}
type=application/vnd.oci.image.manifest.v1+json
case $1 in
seed)
  user=$admin
  api users --data '{"username": "keeper", "email": "keeper@example.com", "realname": "Keeper", "password": "Kept-by-Deplo-2026"}'
  secret=$(docker exec "$3-harbor-core-1" printenv REGISTRY_CREDENTIAL_PASSWORD)
  api registries --data "{\"name\": \"Kept registry\", \"type\": \"docker-registry\", \"url\": \"http://harbor-registry:5000\", \"insecure\": true,
    \"credential\": {\"type\": \"basic\", \"access_key\": \"harbor_registry_user\", \"access_secret\": \"$secret\"}}"
  user=$keeper
  api projects --data '{"project_name": "kept", "metadata": {"public": "false"}}'
  config='{"architecture": "amd64", "os": "linux", "rootfs": {"type": "layers", "diff_ids": []}}'
  push "$config"
  config_digest=$digest
  push "Kept layer"
  image manifests/1.0 -X PUT -H "Content-Type: $type" --data-binary "{\"schemaVersion\": 2, \"mediaType\": \"$type\",
    \"config\": {\"mediaType\": \"application/vnd.oci.image.config.v1+json\", \"digest\": \"$config_digest\", \"size\": ${#config}},
    \"layers\": [{\"mediaType\": \"application/vnd.oci.image.layer.v1.tar\", \"digest\": \"$digest\", \"size\": 10}]}"
  ;;
verify)
  user=$keeper
  api users/current | jq -e '.username == "keeper"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  api projects/kept/repositories/app/artifacts | jq -e '.[0].tags[0].name == "1.0"' >/dev/null || { echo "the image is gone" >&2; exit 1; }
  layer=$(image manifests/1.0 -H "Accept: $type" | jq -re '.layers[0].digest') || { echo "the image cannot be pulled" >&2; exit 1; }
  [ "$(image "blobs/$layer" -L)" = "Kept layer" ] || { echo "the image lost its layer" >&2; exit 1; }
  # It signs in to the other registry with the password it kept.
  user=$admin
  id=$(api registries | jq -re '.[] | select(.name == "Kept registry") | .id') || { echo "the other registry is gone" >&2; exit 1; }
  api registries/ping --data "{\"id\": $id}" || { echo "its password is gone" >&2; exit 1; }
  ;;
esac
