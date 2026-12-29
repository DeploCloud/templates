#!/bin/sh
# An account with a workspace, the document that holds its name and a file, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" "$url/$path" "$@"
}
query() {
  api graphql "$@" | jq -e 'if .errors then error(.errors[0].message) else .data end'
}
account='{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
case $1 in
seed)
  api api/setup/create-admin-user -H "Content-Type: application/json" --data "$account" >/dev/null
  # The update a browser sends when it names a new workspace "Kept workspace".
  id=$(echo AQEBACgBBG1ldGEEbmFtZQF3DktlcHQgd29ya3NwYWNlAA== | base64 -d |
    query -F 'operations={"query": "mutation($init: Upload) { createWorkspace(init: $init) { id } }", "variables": {"init": null}}' \
      -F 'map={"0": ["variables.init"]}' -F "0=@-;filename=init" | jq -re .createWorkspace.id)
  echo "Kept file" | query -F "operations={\"query\": \"mutation(\$blob: Upload!) { setBlob(workspaceId: \\\"$id\\\", blob: \$blob) }\", \"variables\": {\"blob\": null}}" \
    -F 'map={"0": ["variables.blob"]}' -F "0=@-;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  api api/auth/sign-in -H "Content-Type: application/json" --data "$account" >/dev/null || { echo "cannot log in" >&2; exit 1; }
  for id in $(query -H "Content-Type: application/json" --data '{"query": "{ workspaces { id } }"}' | jq -r '.workspaces[].id'); do
    api "api/workspaces/$id/docs/$id" | grep -aq "Kept workspace" || continue
    api "api/workspaces/$id/blobs/kept.txt" | grep -q "Kept file" && exit
    echo "its file is gone" >&2
    exit 1
  done
  echo "the workspace is gone" >&2
  exit 1
  ;;
esac
