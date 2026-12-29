#!/bin/sh
# An account with a resume, its picture and an AI provider's key, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "X-Forwarded-Proto: https" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  api auth/sign-up/email --data '{"name": "Keeper", "username": "keeper", "displayUsername": "keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  id=$(api openapi/resumes --data '{"name": "Kept resume", "slug": "kept-resume", "tags": ["kept"], "withSampleData": true}' | jq -re .)
  picture=$(echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    curl -fsS -m 60 -b "$jar" -H "Origin: https://app.example.com" -F 'data={"json": {}, "meta": [], "maps": [[]]}' -F "0=@-;filename=kept.png;type=image/png" "$url/api/rpc/storage/uploadFile" | jq -re .json.url)
  api "openapi/resumes/$id" -X PATCH --data "{\"operations\": [
    {\"op\": \"replace\", \"path\": \"/picture/url\", \"value\": \"$picture\"}, {\"op\": \"replace\", \"path\": \"/basics/headline\", \"value\": \"Kept headline\"}
  ]}" >/dev/null
  api openapi/ai-providers --data '{"label": "Kept provider", "provider": "openai", "model": "gpt-4o", "apiKey": "sk-kept-provider-2026"}' >/dev/null
  ;;
verify)
  api auth/sign-in/email --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  id=$(api openapi/resumes | jq -re '.[] | select(.name == "Kept resume" and .tags == ["kept"]) | .id') || { echo "the resume is gone" >&2; exit 1; }
  picture=$(api "openapi/resumes/$id" | jq -re '.data | select(.basics.headline == "Kept headline") | .picture.url') || { echo "its text is gone" >&2; exit 1; }
  type=$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$url/api/uploads/${picture#*/uploads/}")
  [ "$type" = image/jpeg ] || { echo "its picture is gone: $type" >&2; exit 1; }
  api openapi/ai-providers | jq -e '.[] | select(.label == "Kept provider" and (.apiKeyPreview | endswith("2026")))' >/dev/null || { echo "the provider's key is gone" >&2; exit 1; }
  ;;
esac
