#!/bin/sh
# An account, a workspace, a document and a provider's key, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json="Content-Type: application/json"
login() {
  token=$(api request-token -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  # Documents are read by a second program, ready a little later.
  for _ in $(seq 60); do
    api system/document-processing-status >/dev/null 2>&1 && break
    sleep 1
  done
  api system/enable-multi-user -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -e .success >/dev/null
  login
  api system/update-env -H "$json" --data '{"OpenAiKey": "sk-kept-by-deplo"}' | jq -e '.error == false' >/dev/null
  slug=$(api workspace/new -H "$json" --data '{"name": "Kept workspace"}' | jq -re .workspace.slug)
  printf 'Kept file' | api "workspace/$slug/upload" -F "file=@-;type=text/plain;filename=kept.txt" | jq -e .success >/dev/null
  ;;
verify)
  login
  api workspaces | jq -e 'any(.workspaces[]; .name == "Kept workspace")' >/dev/null || { echo "the workspace is gone" >&2; exit 1; }
  api "system/local-files?folder=custom-documents" | jq -e 'any(.documents[]; .title == "kept.txt")' >/dev/null || { echo "the document is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/api/setup-complete" | jq -e '.results.OpenAiKey == true' >/dev/null || { echo "the key is gone" >&2; exit 1; }
  ;;
esac
