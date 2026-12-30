#!/bin/sh
# The first account, then a recipe with a photo, an attached file and an API token in its text, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" -H "Origin: https://app.example.com" -H "Referer: https://app.example.com/" -H "X-Forwarded-Proto: https" \
    -H "X-Forwarded-For: 192.0.2.$(($$ % 250 + 1))" -H "X-Session-Token: ${session:-}" "$url/$path" "$@"
}
login() {
  session=$(web _allauth/app/v1/auth/login -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .meta.session_token) || { echo "cannot log in" >&2; exit 1; }
  : >"$work/jar"
}
json="Content-Type: application/json"
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
case $1 in
seed)
  web setup/ >/dev/null
  web setup/ -o /dev/null -H "X-CSRFToken: $(awk '$6 == "csrftoken" {print $7}' "$work/jar")" -d name=keeper -d password=Kept-by-Deplo-2026 -d password_confirm=Kept-by-Deplo-2026
  login
  token=$(web api/access-token/ -H "$json" --data '{"scope": "read write", "expires": "2099-01-01T00:00:00Z"}' | jq -re .token)
  printf 'Kept file' >"$work/kept.pdf"
  file=$(web api/user-file/ -F name=kept -F "file=@$work/kept.pdf;type=application/pdf" | jq -ce '{id, name}')
  recipe=$(web api/recipe/ -H "$json" --data "{\"name\": \"Kept recipe\", \"description\": \"Kept text\", \"servings\": 3, \"steps\": [{\"instruction\": \"$token\", \"file\": $file,
    \"ingredients\": [{\"food\": {\"name\": \"Kept food\"}, \"unit\": {\"name\": \"Kept unit\"}, \"amount\": 7}]}]}" | jq -re .id)
  web "api/recipe/$recipe/image/" -X PUT -F "image=@$work/kept.png;type=image/png" >/dev/null
  ;;
verify)
  login
  id=$(web "api/recipe/?query=Kept" | jq -re '.results[] | select(.name == "Kept recipe") | .id') || { echo "the recipe is gone" >&2; exit 1; }
  web "api/recipe/$id/" >"$work/recipe"
  jq -e '.description == "Kept text" and .servings == 3 and (.steps[0].ingredients[0] | .food.name == "Kept food" and .unit.name == "Kept unit" and .amount == 7)' "$work/recipe" >/dev/null || { echo "the recipe lost its content" >&2; exit 1; }
  image=$(jq -re .image "$work/recipe") || { echo "its photo is gone" >&2; exit 1; }
  web "${image#*://*/}" | head -c 4 | grep -q PNG || { echo "its photo is gone from the disk: $image" >&2; exit 1; }
  web "api/download-file/$(jq -re '.steps[0].file.id' "$work/recipe")/" >"$work/kept.zip"
  [ "$(unzip -p "$work/kept.zip")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Host: app.example.com" -H "Authorization: Bearer $(jq -r '.steps[0].instruction' "$work/recipe")" "$url/api/recipe/$id/" | jq -e '.name == "Kept recipe"' >/dev/null || { echo "the API token does not work any more" >&2; exit 1; }
  ;;
esac
