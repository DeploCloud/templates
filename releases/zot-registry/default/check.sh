#!/bin/sh
# An image of 1 MB pushed the way docker does, and the star and the bookmark its user gave it on the web page.
set -eu
url=$2
password=$(docker inspect "$3-zot-registry-auth-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ZOT_PASSWORD=//p')
manifest=application/vnd.oci.image.manifest.v1+json
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/v2/$path" "$@"
}
digest() { echo "sha256:$(sha256sum "$1" | cut -d ' ' -f 1)"; }
push() { api "kept/image/blobs/uploads/?digest=$(digest "$1")" -H "Content-Type: application/octet-stream" --data-binary "@$1"; }
descriptor() { echo "{\"mediaType\": \"application/vnd.oci.image.$2\", \"digest\": \"$(digest "$1")\", \"size\": $(wc -c <"$1")}"; }
api "" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  mkdir "$work/files"
  seq 150000 >"$work/files/kept.txt"
  tar cf "$work/layer" -C "$work/files" kept.txt
  echo "{\"architecture\": \"amd64\", \"os\": \"linux\", \"config\": {\"Labels\": {\"kept\": \"Kept text\"}}, \"rootfs\": {\"type\": \"layers\", \"diff_ids\": [\"$(digest "$work/layer")\"]}}" >"$work/config"
  push "$work/layer"
  push "$work/config"
  echo "{\"schemaVersion\": 2, \"mediaType\": \"$manifest\", \"config\": $(descriptor "$work/config" config.v1+json), \"layers\": [$(descriptor "$work/layer" layer.v1.tar)]}" >"$work/manifest"
  api kept/image/manifests/1.0 -X PUT -H "Content-Type: $manifest" --data-binary "@$work/manifest"
  api "_zot/ext/userprefs?action=toggleStar&repo=kept/image" -X PUT
  api "_zot/ext/userprefs?action=toggleBookmark&repo=kept/image" -X PUT
  ;;
verify)
  api kept/image/manifests/1.0 -H "Accept: $manifest" -o "$work/manifest" || { echo "the image is gone" >&2; exit 1; }
  for part in .config '.layers[0]'; do
    sum=$(jq -re "$part.digest" "$work/manifest")
    api "kept/image/blobs/$sum" -L -o "$work/part" || { echo "a part of the image is gone" >&2; exit 1; }
    [ "$(digest "$work/part")" = "$sum" ] || { echo "a part of the image is damaged" >&2; exit 1; }
  done
  tar xOf "$work/part" kept.txt | tail -n 1 | grep -qx 150000 || { echo "the image's file is gone" >&2; exit 1; }
  for list in StarredRepos BookmarkedRepos; do
    api _zot/ext/search -G --data-urlencode "query={ $list { Results { Name } } }" | jq -e --arg list "$list" 'any(.data[$list].Results[]; .Name == "kept/image")' >/dev/null || { echo "$list does not have the image any more" >&2; exit 1; }
  done
  ;;
esac
