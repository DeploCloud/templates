#!/bin/sh
# A project with a translated text and its screenshot, through the app's own API.
set -eu
url=$2
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
password=$(docker exec "$3-tolgee-1" printenv TOLGEE_AUTHENTICATION_INITIAL_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
token=$(jq -n --arg password "$password" '{username: "admin", $password}' | curl -fsS -m 60 "$url/api/public/generatetoken" -H "Content-Type: application/json" --data @- | jq -re .accessToken) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  team=$(api /v2/organizations | jq -re '._embedded.organizations[0].id')
  project=$(json /v2/projects --data "{\"name\": \"Kept project\", \"organizationId\": $team, \"baseLanguageTag\": \"en\", \"languages\": [{\"name\": \"English\", \"originalName\": \"English\", \"tag\": \"en\", \"flagEmoji\": \"\"},
    {\"name\": \"Italian\", \"originalName\": \"Italiano\", \"tag\": \"it\", \"flagEmoji\": \"\"}]}" | jq -re .id)
  key=$(json "/v2/projects/$project/keys/create" --data '{"name": "kept.key", "translations": {"en": "Kept text", "it": "Testo tenuto"}}' | jq -re .id)
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  echo $png | base64 -d >"$file"
  api "/v2/projects/$project/keys/$key/screenshots" -F "screenshot=@$file;filename=kept.png;type=image/png" >/dev/null
  ;;
verify)
  project=$(api /v2/projects | jq -re '._embedded.projects[]? | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  key=$(api "/v2/projects/$project/translations?languages=en&languages=it" | jq -re '._embedded.keys[] | select(.keyName == "kept.key" and .translations.en.text == "Kept text" and .translations.it.text == "Testo tenuto") | .keyId') ||
    { echo "its text is gone" >&2; exit 1; }
  shot=$(api "/v2/projects/$project/keys/$key/screenshots" | jq -re '._embedded.screenshots[0].fileUrl' | sed 's|^https*://[^/]*||')
  # The app encodes the picture again: the first 24 bytes tell its type and size.
  [ "$(api "$shot" | head -c 24 | base64 -w 0)" = "$(echo $png | cut -c1-32)" ] || { echo "its screenshot is gone" >&2; exit 1; }
  ;;
esac
