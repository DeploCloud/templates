#!/bin/sh
# The first setup, then a challenge with its flag, its attached file and an access token in its text, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/$path" "$@"
}
nonce() { web "$1" | sed -n "s/.*csrfNonce['\"]*: *[\"']\([0-9a-f]*\).*/\1/p" | head -n 1; }
json="Content-Type: application/json"
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Token $token" -H "$json" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  web setup -o /dev/null --form-string "nonce=$(nonce setup)" -F "ctf_name=Kept contest" -F "ctf_description=Kept text" -F user_mode=users -F name=keeper -F email=keeper@example.com -F password=Kept-by-Deplo-2026
  nonce=$(nonce admin/statistics)
  token=$(web api/v1/tokens -H "$json" -H "CSRF-Token: $nonce" --data '{"expiration": "2099-01-01", "description": "Kept token"}' | jq -re .data.value)
  challenge=$(api challenges --data "{\"name\": \"Kept challenge\", \"category\": \"Kept\", \"description\": \"$token\", \"value\": 70, \"type\": \"standard\", \"state\": \"visible\"}" | jq -re .data.id)
  api flags --data "{\"challenge_id\": $challenge, \"content\": \"kept{flag}\", \"type\": \"static\", \"data\": \"\"}" >/dev/null
  printf 'Kept file' >"$work/kept.txt"
  web api/v1/files --form-string "nonce=$nonce" -F "file=@$work/kept.txt;type=text/plain" -F type=challenge -F "challenge=$challenge" >/dev/null
  ;;
verify)
  web login -o /dev/null -d name=keeper -d password=Kept-by-Deplo-2026 --data-urlencode "nonce=$(nonce login)"
  challenge=$(web "api/v1/challenges?view=admin" -H "$json" | jq -re '.data[] | select(.name == "Kept challenge" and .value == 70) | .id') || { echo "the challenge is gone, or cannot log in" >&2; exit 1; }
  token=$(web "api/v1/challenges/$challenge" -H "$json" | jq -re .data.description)
  api users/me | jq -e '.data.name == "keeper"' >/dev/null || { echo "the access token does not work any more" >&2; exit 1; }
  api "challenges/$challenge/flags" | jq -e 'any(.data[]; .content == "kept{flag}")' >/dev/null || { echo "its flag is gone" >&2; exit 1; }
  file=$(api "challenges/$challenge/files" | jq -re '.data[0].location') || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(web "files/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
