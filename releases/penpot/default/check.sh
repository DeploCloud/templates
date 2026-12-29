#!/bin/sh
# An account, a design file and an image uploaded in it, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
image=$(mktemp)
trap 'rm -f "$jar" "$image"' EXIT
# One white pixel.
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg== | base64 -d >"$image"
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Accept: application/json" -H "X-Client: check" "$url/api/main/methods/$path" "$@"
}
json="Content-Type: application/json"
login() {
  project=$(api login-with-password -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .defaultProjectId) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  token=$(api prepare-register-profile -H "$json" --data '{"fullname": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token)
  api register-profile -H "$json" --data "{\"token\": \"$token\"}" >/dev/null
  login
  file=$(api create-file -H "$json" --data "{\"name\": \"Kept file\", \"projectId\": \"$project\"}" | jq -re .id)
  media=$(api upload-file-media-object -F "file-id=$file" -F is-local=true -F name=kept -F "content=@$image;type=image/png;filename=kept.png" | jq -re .mediaId)
  # The image is found again by the name of the file that uses it.
  api rename-file -H "$json" --data "{\"id\": \"$file\", \"name\": \"Kept file $media\"}" >/dev/null
  ;;
verify)
  login
  media=$(api "get-project-files?project-id=$project" | jq -re '.[] | select(.name | startswith("Kept file ")) | .name | ltrimstr("Kept file ")') ||
    { echo "the design file is gone" >&2; exit 1; }
  curl -fsS -m 30 -b "$jar" "$url/assets/by-id/$media" | cmp -s - "$image" || { echo "its image is gone" >&2; exit 1; }
  ;;
esac
