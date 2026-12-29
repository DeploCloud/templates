#!/bin/sh
# An account, a page, an uploaded file and a provider with its key, through the app's own API.
set -eu
url=$2
project=$3
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "Content-Type: application/json" "$url/$path" "$@"
}
send() { web "trpc/lambda/$1" --data "{\"json\": $2}" | jq -e .result.data.json; }
ask() { web "trpc/lambda/$1" -G --data-urlencode "input={\"json\": $2}" | jq -e .result.data.json; }
# The storage has its own route on the app's domain, and its addresses are signed for that name.
storage() {
  address=$1
  shift
  docker exec -i "$project-lobehub-s3-1" curl -fsS -m 30 -H "Host: app.example.com" "http://127.0.0.1:9000/${address#https://app.example.com/}" "$@"
}
case $1 in
seed)
  web api/auth/sign-up/email --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  send document.createDocument '{"title": "Kept page", "content": "Kept text", "fileType": "custom/document"}' >/dev/null
  send aiProvider.createAiProvider '{"id": "kept", "name": "Kept provider", "source": "custom", "keyVaults": {"apiKey": "Kept-by-Deplo-2026", "baseURL": "https://kept.example.com"}}' >/dev/null
  address=$(send upload.createS3PreSignedUrl '{"pathname": "files/kept/kept.txt", "size": 9}' | jq -r .)
  printf 'Kept file' | storage "$address" -X PUT --data-binary @-
  hash=$(printf 'Kept file' | sha256sum | cut -d ' ' -f 1)
  send file.createFile "{\"name\": \"kept.txt\", \"fileType\": \"text/plain\", \"size\": 9, \"hash\": \"$hash\", \"url\": \"files/kept/kept.txt\"}" >/dev/null
  ;;
verify)
  web api/auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  id=$(ask document.queryDocuments '{}' | jq -re '.items[] | select(.title == "Kept page") | .id') || { echo "the page is gone" >&2; exit 1; }
  ask document.getDocumentById "{\"id\": \"$id\"}" | jq -e '.content == "Kept text"' >/dev/null || { echo "the page lost its text" >&2; exit 1; }
  ask aiProvider.getAiProviderById '{"id": "kept"}' | jq -e '.keyVaults.apiKey == "Kept-by-Deplo-2026"' >/dev/null || { echo "the provider or its key is gone" >&2; exit 1; }
  id=$(ask file.getFiles '{}' | jq -re '.[] | select(.name == "kept.txt") | .id') || { echo "the file is gone" >&2; exit 1; }
  address=$(curl -fsS -m 30 -o /dev/null -w '%{redirect_url}' "$url/f/$id")
  [ "$(storage "$address")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
