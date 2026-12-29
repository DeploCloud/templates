#!/bin/sh
# The first account, a stored value, a file, and a flow run with a secret input, through the app's own API. Running it
# again takes the key that encrypted the secret.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -u keeper@example.com:Kept-by-Deplo-2026 "$url/api/v1/main/$path" "$@"
}
# Waits for the end of a run, which only succeeds with the right secret.
ran() {
  for _ in $(seq 60); do
    run=$(api "executions/$1")
    case $(echo "$run" | jq -r .state.current) in
    SUCCESS) return ;;
    FAILED | KILLED | WARNING) return 1 ;;
    esac
    sleep 1
  done
  return 1
}
case $1 in
seed)
  curl -fsS -m 60 -o /dev/null -H "Content-Type: application/json" "$url/api/v1/main/basicAuth" \
    --data '{"uid": "keeper", "username": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  api flows -H "Content-Type: application/x-yaml" --data-binary @- >/dev/null <<'YAML'
id: kept
namespace: kept
inputs:
  - id: key
    type: SECRET
tasks:
  - id: read
    type: io.kestra.plugin.core.execution.Assert
    conditions:
      - "{{ inputs.key == 'kept-secret' }}"
YAML
  api namespaces/kept/kv/kept -X PUT -H "Content-Type: text/plain" --data '"Kept text"' >/dev/null
  printf 'Kept file' | api "namespaces/kept/files?path=/kept.txt" -F "fileContent=@-;filename=kept.txt" >/dev/null
  id=$(api "executions/kept/kept?labels=by:keeper" -F key=kept-secret | jq -re .id)
  ran "$id" || { echo "the flow does not run: $run" >&2; exit 1; }
  ;;
verify)
  api flows/kept/kept >/dev/null || { echo "the account or its flow is gone" >&2; exit 1; }
  api namespaces/kept/kv/kept | jq -e '.value == "Kept text"' >/dev/null || { echo "the stored value is gone" >&2; exit 1; }
  [ "$(api "namespaces/kept/files?path=/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  id=$(api executions/search | jq -re '[.results[] | select(any(.labels[]?; .key == "by" and .value == "keeper"))] | last | .id') || { echo "the run is gone" >&2; exit 1; }
  again=$(api "executions/$id/actions/replay" -X POST | jq -re .id)
  ran "$again" || { echo "the flow lost its secret: $run" >&2; exit 1; }
  ;;
esac
