#!/bin/sh
# The first account, a repository with a file, a pull request with a picture, a secret and a package in a registry, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  api "api/v1/$path" -H "Content-Type: application/json" "$@"
}
repo=repos/kept/code/+
case $1 in
seed)
  token=$(json register --data '{"uid": "keeper", "display_name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .access_token)
  json spaces --data '{"identifier": "kept", "is_public": false}' >/dev/null
  json repos --data '{"parent_ref": "kept", "identifier": "code", "default_branch": "main", "readme": true}' >/dev/null
  json $repo/commits --data '{"title": "Kept commit", "branch": "main", "new_branch": "kept", "actions": [{"action": "CREATE", "path": "kept.txt", "payload": "Kept file", "encoding": "utf8"}]}' >/dev/null
  picture=$(api api/v1/$repo/uploads --data-binary "@$work/kept.png" -H "Content-Type: image/png" | jq -re .file_path)
  json $repo/pullreq --data "{\"title\": \"Kept change\", \"description\": \"![kept]($picture)\", \"source_branch\": \"kept\", \"target_branch\": \"main\"}" >/dev/null
  json secrets --data '{"space_ref": "kept", "identifier": "kept-secret", "description": "Kept key", "data": "kept-secret"}' >/dev/null
  json "registry?space_ref=kept" --data '{"identifier": "packages", "packageType": "GENERIC", "parentRef": "kept", "config": {"type": "VIRTUAL"}}' >/dev/null
  api pkg/kept/packages/generic/tool/1.0.0 -X PUT -F filename=kept.txt -F "file=@-;filename=kept.txt" >/dev/null <<'TEXT'
Kept package
TEXT
  ;;
verify)
  token=$(json login --data '{"login_identifier": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
  [ "$(json "$repo/raw/kept.txt?git_ref=refs/heads/kept")" = "Kept file" ] || { echo "the repository is gone" >&2; exit 1; }
  picture=$(json $repo/pullreq/1 | jq -re 'select(.title == "Kept change" and .state == "open") | .description' | sed 's/.*(\(.*\))/\1/') || { echo "the pull request is gone" >&2; exit 1; }
  api "api/v1/$repo/uploads/$picture" -L | cmp -s - "$work/kept.png" || { echo "its picture is gone" >&2; exit 1; }
  json secrets/kept%2Fkept-secret | jq -e '.description == "Kept key"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  [ "$(api "pkg/kept/packages/generic/tool/1.0.0?filename=kept.txt")" = "Kept package" ] || { echo "the package is gone" >&2; exit 1; }
  ;;
esac
