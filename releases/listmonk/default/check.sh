#!/bin/sh
# An account, a subscriber on a list, a draft campaign and an uploaded picture, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
file=$(mktemp)
trap 'rm -f "$jar" "$file"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$file"
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/$path" "$@"
}
json="Content-Type: application/json"
login() {
  api admin/login -o /dev/null --data-urlencode next=/admin -d username=keeper -d password=Kept-by-Deplo-2026 "$@"
  api api/profile | jq -e '.data.username == "keeper"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  # The first login creates the account.
  login -d email=keeper@example.com -d password2=Kept-by-Deplo-2026
  list=$(api api/lists -H "$json" --data '{"name": "Kept list", "type": "private", "optin": "single", "tags": []}' | jq -re .data.id)
  api api/subscribers -H "$json" --data "{\"email\": \"reader@example.com\", \"name\": \"Kept reader\", \"status\": \"enabled\", \"lists\": [$list], \"attribs\": {\"city\": \"Kept city\"}}" >/dev/null
  api api/campaigns -H "$json" --data "{\"name\": \"Kept campaign\", \"subject\": \"Kept subject\", \"lists\": [$list], \"type\": \"regular\", \"content_type\": \"html\", \"body\": \"<p>Kept text</p>\", \"messenger\": \"email\"}" >/dev/null
  api api/media -F "file=@$file;filename=kept.png;type=image/png" >/dev/null
  ;;
verify)
  login
  list=$(api api/lists | jq -re '.data.results[] | select(.name == "Kept list") | .id') || { echo "the list is gone" >&2; exit 1; }
  api "api/subscribers?list_id=$list" | jq -e '.data.results[] | select(.email == "reader@example.com" and .attribs.city == "Kept city")' >/dev/null || { echo "the subscriber is gone" >&2; exit 1; }
  campaign=$(api api/campaigns | jq -re '.data.results[] | select(.name == "Kept campaign") | .id') || { echo "the campaign is gone" >&2; exit 1; }
  api "api/campaigns/$campaign" | jq -e '.data | .subject == "Kept subject" and (.body | contains("Kept text"))' >/dev/null || { echo "the campaign lost its text" >&2; exit 1; }
  image=$(api api/media | jq -re '.data.results[] | select(.filename == "kept.png") | .url') || { echo "the picture is gone" >&2; exit 1; }
  api "uploads/${image#*/uploads/}" | cmp -s - "$file" || { echo "the picture lost its content: $image" >&2; exit 1; }
  ;;
esac
