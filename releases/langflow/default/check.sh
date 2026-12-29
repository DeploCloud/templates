#!/bin/sh
# A flow, an uploaded file and a stored credential, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-langflow-1" printenv LANGFLOW_SUPERUSER_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
for _ in $(seq 30); do
  token=$(api v1/login --data-urlencode username=admin --data-urlencode "password=$password" 2>/dev/null | jq -re .access_token) && break
  sleep 2
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api v1/flows/ -H "Content-Type: application/json" --data '{"name": "Kept flow", "description": "Kept text", "data": {"nodes": [], "edges": []}}' >/dev/null
  api v1/variables/ -H "Content-Type: application/json" --data '{"name": "KEPT_KEY", "value": "kept-secret", "type": "Credential", "default_fields": []}' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf 'Kept file' >"$file"
  api v2/files/ -F "file=@$file;type=text/plain;filename=kept.txt" >/dev/null
  ;;
verify)
  api v1/flows/ | jq -e 'any(.[]; .name == "Kept flow" and .description == "Kept text")' >/dev/null || { echo "the flow is gone" >&2; exit 1; }
  api v1/variables/ | jq -e 'any(.[]; .name == "KEPT_KEY" and .has_value)' >/dev/null || { echo "the credential is gone" >&2; exit 1; }
  id=$(api v2/files/ | jq -re '.[] | select(.name == "kept") | .id') || { echo "the file is gone" >&2; exit 1; }
  [ "$(api "v2/files/$id")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
