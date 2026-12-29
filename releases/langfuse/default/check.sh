#!/bin/sh
# The first account with a project, a trace with a picture, and the project's API key kept in a prompt, through the app's own API.
set -eu
url=$2
project=$3
trace=6b6570742062792064657020746f2031
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
echo "$picture" | base64 -d >"$work/kept.png"
site() { curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$@"; }
# curl keeps no Secure cookies over plain http, so this does.
web() {
  path=$1
  shift
  site -D "$work/head" -H "Cookie: $(tr '\n' ' ' <"$work/jar")" "$url/api/$path" "$@"
  tr -d '\r' <"$work/head" | awk 'tolower($1) == "set-cookie:" {print $2}' | cat - "$work/jar" | awk -F= '!seen[$1]++' >"$work/new"
  mv "$work/new" "$work/jar"
}
json() {
  path=$1
  shift
  web "$path" -H "Content-Type: application/json" "$@"
}
api() {
  path=$1
  shift
  site -u "$key" -H "Content-Type: application/json" "$url/api/public/$path" "$@"
}
# The bucket's public address is the app's own, on a path of its own.
bucket() {
  link=$1
  shift
  site "http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$project-langfuse-minio-1"):9000/${link#https://app.example.com/}" "$@"
}
login() {
  csrf=$(web auth/csrf | jq -r .csrfToken)
  web auth/callback/credentials -o /dev/null --data-urlencode "csrfToken=$csrf" -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d json=true || true
  web auth/session >"$work/session"
  jq -e '.user.email == "keeper@example.com"' "$work/session" >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
new_key() { json trpc/projectApiKeys.create --data "{\"json\": {\"projectId\": \"$1\", \"name\": \"$2\"}}" | jq -re '.result.data.json | "\(.publicKey):\(.secretKey)"'; }
traced() { api "v2/observations?traceId=$trace&fields=core,basic,io" | jq -e '.data[] | select(.name == "Kept trace") | .input | tostring | contains("Kept question")' >/dev/null; }
case $1 in
seed)
  json auth/signup -o /dev/null --data '{"name": "Kept Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  login
  org=$(json trpc/organizations.create --data '{"json": {"name": "Kept organization", "aiFeaturesEnabled": false}}' | jq -re .result.data.json.id)
  id=$(json trpc/projects.create --data "{\"json\": {\"name\": \"Kept project\", \"orgId\": \"$org\"}}" | jq -re .result.data.json.id)
  key=$(new_key "$id" "Kept key")
  api v2/prompts -o /dev/null --data "{\"name\": \"kept-key\", \"prompt\": \"$key\", \"labels\": [\"production\"]}"
  now=$(date +%s)
  api otel/v1/traces -o /dev/null -H "x-langfuse-ingestion-version: 4" --data "{\"resourceSpans\": [{\"resource\": {\"attributes\": []}, \"scopeSpans\": [{\"scope\": {\"name\": \"kept\"}, \"spans\": [{
    \"traceId\": \"$trace\", \"spanId\": \"6b65707462796465\", \"name\": \"Kept trace\", \"kind\": 1, \"status\": {},
    \"startTimeUnixNano\": \"${now}000000000\", \"endTimeUnixNano\": \"${now}500000000\",
    \"attributes\": [{\"key\": \"langfuse.observation.input\", \"value\": {\"stringValue\": \"Kept question\"}}]}]}]}]}"
  hash=$(openssl dgst -sha256 -binary "$work/kept.png" | base64)
  api media --data "{\"traceId\": \"$trace\", \"field\": \"input\", \"contentType\": \"image/png\", \"contentLength\": $(wc -c <"$work/kept.png"), \"sha256Hash\": \"$hash\"}" >"$work/media"
  bucket "$(jq -re .uploadUrl "$work/media")" -T "$work/kept.png" -H "Content-Type: image/png" -H "x-amz-checksum-sha256: $hash"
  api "media/$(jq -r .mediaId "$work/media")" -X PATCH -o /dev/null --data "{\"uploadedAt\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\", \"uploadHttpStatus\": 200}"
  api v2/prompts -o /dev/null --data "{\"name\": \"kept-picture\", \"prompt\": $(jq .mediaId "$work/media"), \"labels\": [\"production\"]}"
  for _ in $(seq 40); do
    traced && exit 0
    sleep 3
  done
  echo "the trace never showed up: $(api "v2/observations?traceId=$trace")" >&2
  exit 1
  ;;
verify)
  login
  id=$(jq -re '.user.organizations[].projects[] | select(.name == "Kept project") | .id' "$work/session") || { echo "the project is gone" >&2; exit 1; }
  key=$(new_key "$id" "Check key")
  key=$(api v2/prompts/kept-key | jq -re .prompt) || { echo "the prompt with the key is gone" >&2; exit 1; }
  picture=$(api v2/prompts/kept-picture | jq -re .prompt) || { echo "the key made before works no more" >&2; exit 1; }
  traced || { echo "the trace is gone" >&2; exit 1; }
  bucket "$(api "media/$picture" | jq -re .url)" | cmp -s - "$work/kept.png" || { echo "the picture lost its content" >&2; exit 1; }
  ;;
esac
