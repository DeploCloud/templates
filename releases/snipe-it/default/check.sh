#!/bin/sh
# The first setup, then an asset with a file and a field the app keeps encrypted, through its own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "X-Forwarded-Host: app.example.com" "$url/$path" "$@"
}
csrf() { web "$1" | grep -o 'name="_token"[^>]*value="[^"]*"' | head -n 1 | sed 's/.*value="//; s/"$//'; }
api() {
  path=$1
  shift
  web "api/v1/$path" -H "Accept: application/json" -H "Authorization: Bearer $token" "$@"
}
add() {
  answer=$(api "$1" -H "Content-Type: application/json" --data "$2")
  echo "$answer" | jq -ce 'select(.status == "success") | .payload' || { echo "$1: $answer" >&2; return 1; }
}
key() { token=$(docker exec -u docker -w /var/www/html "$3-snipe-it-1" php artisan snipeit:make-api-key --user_id=1 --name=kept --key-only | tail -n 1); }
case $1 in
seed)
  web setup/migrate -o /dev/null --data-urlencode "_token=$(csrf setup)"
  web setup/user -o /dev/null --data-urlencode "_token=$(csrf setup/user)" -d "site_name=Kept assets" -d first_name=Keeper -d last_name=Kept -d username=keeper \
    -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d password_confirmation=Kept-by-Deplo-2026 -d email_domain=example.com -d email_format=filastname
  key "$@"
  category=$(add categories '{"name": "Kept category", "category_type": "asset"}' | jq .id)
  status=$(add statuslabels '{"name": "Kept status", "type": "deployable"}' | jq .id)
  set=$(add fieldsets '{"name": "Kept fields"}' | jq .id)
  field=$(add fields '{"name": "Kept key", "element": "text", "format": "ANY", "field_encrypted": 1}')
  add "fields/$(echo "$field" | jq .id)/associate" "{\"fieldset_id\": $set}" >/dev/null
  model=$(add models "{\"name\": \"Kept model\", \"category_id\": $category, \"fieldset_id\": $set}" | jq .id)
  column=$(api fields | jq -re '.rows[] | select(.name == "Kept key") | .db_column_name')
  asset=$(add hardware "{\"asset_tag\": \"KEPT-1\", \"name\": \"Kept laptop\", \"model_id\": $model, \"status_id\": $status, \"$column\": \"kept-secret\"}" | jq .id)
  printf 'Kept file' >"$work/kept.txt"
  api "hardware/$asset/files" -F "file[]=@$work/kept.txt;type=text/plain" | jq -e '.status == "success"' >/dev/null
  ;;
verify)
  page=$(web login --data-urlencode "_token=$(csrf login)" -d username=keeper -d password=Kept-by-Deplo-2026 -o /dev/null -w '%{redirect_url}')
  web account/profile -o /dev/null -w '%{http_code}' | grep -q 200 || { echo "cannot log in: $page" >&2; exit 1; }
  key "$@"
  asset=$(api hardware/bytag/KEPT-1)
  echo "$asset" | jq -e '.name == "Kept laptop"' >/dev/null || { echo "the asset is gone" >&2; exit 1; }
  echo "$asset" | jq -e '.custom_fields["Kept key"].value == "kept-secret"' >/dev/null || { echo "its encrypted field is gone" >&2; exit 1; }
  id=$(echo "$asset" | jq .id)
  file=$(api "hardware/$id/files" | jq -re '.rows[0].id') || { echo "its file is gone" >&2; exit 1; }
  [ "$(api "hardware/$id/files/$file")" = "Kept file" ] || { echo "its file lost its content" >&2; exit 1; }
  ;;
esac
