#!/bin/sh
# A client's project with a tracked hour and a profile photo, made by the account the app creates.
set -eu
url=$2
email=$(docker exec "$3-solidtime-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-solidtime-1" printenv ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
: >"$work/jar"
# It answers only to its own name, and its cookies only travel over https: curl's own jar would keep them back.
web() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -D "$work/head" -H "Host: app.example.com" -H "Accept: application/json" -H "Cookie: $(paste -s -d ';' "$work/jar")" \
    -H "X-XSRF-TOKEN: $(sed -n 's/^XSRF-TOKEN=//p' "$work/jar" | sed 's/%3D/=/g')" "$url/$path" "$@" >"$work/body" || { echo "$path is refused: $(cut -c1-300 "$work/body")" >&2; return 1; }
  cat "$work/body"
  { sed -n 's/^set-cookie: \([^;]*\).*/\1/Ip' "$work/head"; cat "$work/jar"; } | awk -F= '!seen[$1]++' >"$work/new"
  mv "$work/new" "$work/jar"
}
json() {
  path=$1
  shift
  web "$path" -H "Content-Type: application/json" "$@"
}
picture() {
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d
}
web login -o /dev/null
json login -o /dev/null --data "{\"email\": \"$email\", \"password\": \"$password\"}" || { echo "cannot log in" >&2; exit 1; }
web dashboard -o /dev/null
member=$(web api/v1/users/me/memberships | jq -ce '.data[0]') || { echo "cannot read the account" >&2; exit 1; }
space=api/v1/organizations/$(echo "$member" | jq -r .organization.id)
case $1 in
seed)
  client=$(json "$space/clients" --data '{"name": "Kept client"}' | jq -re .data.id)
  project=$(json "$space/projects" --data "{\"name\": \"Kept project\", \"color\": \"#ef5350\", \"is_billable\": true, \"billable_rate\": 4200, \"client_id\": \"$client\"}" | jq -re .data.id)
  json "$space/time-entries" --data "{\"member_id\": \"$(echo "$member" | jq -r .id)\", \"project_id\": \"$project\", \"description\": \"Kept hour\",
    \"start\": \"2026-01-05T09:00:00Z\", \"end\": \"2026-01-05T10:00:00Z\", \"billable\": true}" >/dev/null
  user=$(web api/v1/users/me | jq -re .data.id)
  json "api/v1/users/$user" -X PUT --data "{\"photo\": \"data:image/png;base64,$(picture | base64 -w 0)\"}" >/dev/null
  ;;
verify)
  project=$(web "$space/projects" | jq -re '.data[] | select(.name == "Kept project" and .billable_rate == 4200) | .id') || { echo "the project is gone" >&2; exit 1; }
  web "$space/time-entries" | jq -e --arg project "$project" 'any(.data[]; .description == "Kept hour" and .duration == 3600 and .project_id == $project)' >/dev/null ||
    { echo "the tracked hour is gone" >&2; exit 1; }
  photo=$(web api/v1/users/me | jq -re .data.profile_photo_url)
  web "${photo#https://app.example.com/}" -o "$work/photo" || { echo "the photo is gone: $photo" >&2; exit 1; }
  picture | cmp -s - "$work/photo" || { echo "the photo changed" >&2; exit 1; }
  ;;
esac
