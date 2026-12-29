#!/bin/sh
# The first setup, a published post, a picture and an AI provider's key, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/admin/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
login() { json cms/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  json cms/setup --data '{"siteName": "Kept site", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "displayName": "Keeper"}' >/dev/null
  login
  json cms/auth/step-up --data '{"password": "Kept-by-Deplo-2026"}' >/dev/null
  post=$(json cms/data/tables/posts/rows --data '{"cells": {"title": "Kept post", "slug": "kept", "body": "Kept text"}}' | jq -re .row.id)
  json "cms/data/rows/$post/publish" --data '{}' >/dev/null
  json cms/publish --data '{}' >/dev/null
  api cms/media -F "file=@$work/kept.png;type=image/png" >/dev/null
  json ai/credentials --data '{"providerId": "openai-compatible", "authMode": "baseUrl", "displayLabel": "Kept provider", "baseUrl": "http://127.0.0.1:9321", "apiKey": "kept-secret"}' >/dev/null
  ;;
verify)
  login
  curl -fsS -m 30 "$url/admin/api/cms/public-site" | jq -e '.name == "Kept site"' >/dev/null || { echo "the site is gone" >&2; exit 1; }
  api cms/data/tables/posts/rows | jq -e 'any(.rows[]; .status == "published" and .cells.title == "Kept post" and .cells.body == "Kept text")' >/dev/null ||
    { echo "the post is gone: $(api cms/data/tables/posts/rows)" >&2; exit 1; }
  curl -fsS -m 30 -o /dev/null "$url/" || { echo "the published page is gone" >&2; exit 1; }
  picture=$(api cms/media | jq -re '.assets[0].publicPath') || { echo "the picture is gone: $(api cms/media)" >&2; exit 1; }
  curl -fsS -m 30 "$url$picture" | cmp -s - "$work/kept.png" || { echo "the picture lost its content" >&2; exit 1; }
  # The key is never shown: a provider in the app's own container answers only to it.
  docker exec "$3-instatic-1" timeout 40 bun -e 'Bun.serve({port: 9321, hostname: "127.0.0.1", fetch: (r) =>
    r.headers.get("authorization") === "Bearer kept-secret" ? Response.json({data: [{id: "kept"}]}) : new Response("", {status: 401})})' >/dev/null 2>&1 &
  key=$(api ai/credentials | jq -re '.credentials[] | select(.displayLabel == "Kept provider") | .id') || { echo "the provider is gone" >&2; exit 1; }
  for _ in $(seq 15); do
    test=$(json "ai/credentials/$key/test" --data '{}')
    ! echo "$test" | jq -e .ok >/dev/null || exit 0
    sleep 1
  done
  echo "its key is gone: $test" >&2
  exit 1
  ;;
esac
