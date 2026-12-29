#!/bin/sh
# An account, an application with its icon and the secret it signs in with, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-authentik-1" printenv AUTHENTIK_BOOTSTRAP_PASSWORD)
icon=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsSL -m 60 -b "$jar" -c "$jar" -H "Accept: application/json" -H "X-authentik-CSRF: $(awk '$6 == "authentik_csrf" {print $7}' "$jar")" "$url/api/v3/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
# The sign-in page asks one thing after the other.
login() {
  : >"$jar"
  flow=flows/executor/default-authentication-flow/
  api "$flow" | jq -e '.component == "ak-stage-identification"' >/dev/null &&
    json "$flow" --data "{\"component\": \"ak-stage-identification\", \"uid_field\": \"$1\"}" | jq -e '.component == "ak-stage-password"' >/dev/null &&
    json "$flow" --data "{\"component\": \"ak-stage-password\", \"password\": \"$2\"}" | jq -e '.component == "xak-flow-redirect"' >/dev/null &&
    api core/users/me/ | jq -e --arg name "$1" '.user.username == $name' >/dev/null
}
flow() { api "flows/instances/$1/" | jq -re .pk; }
token() {
  curl -fsS -m 60 "$url/application/o/token/" -d grant_type=client_credentials -d client_id=kept -d client_secret="Kept-by-Deplo-2026" | jq -re .access_token >/dev/null
}
case $1 in
seed)
  # The worker prepares the sign-in page and the admin after the app is up.
  for _ in $(seq 100); do
    login akadmin "$password" 2>/dev/null && allow=$(flow default-provider-authorization-implicit-consent 2>/dev/null) && leave=$(flow default-provider-invalidation-flow 2>/dev/null) && break
    sleep 2
  done
  [ -n "${leave:-}" ] || { echo "the admin cannot log in" >&2; login akadmin "$password"; exit 1; }
  user=$(json core/users/ --data '{"username": "keeper", "name": "Keeper", "email": "keeper@example.com", "path": "users"}' | jq -re .pk)
  json "core/users/$user/set_password/" --data '{"password": "Kept-by-Deplo-2026"}'
  provider=$(json providers/oauth2/ --data "{\"name\": \"Kept provider\", \"authorization_flow\": \"$allow\", \"invalidation_flow\": \"$leave\",
    \"grant_types\": [\"authorization_code\", \"client_credentials\"], \"client_id\": \"kept\", \"client_secret\": \"Kept-by-Deplo-2026\",
    \"redirect_uris\": [{\"matching_mode\": \"strict\", \"url\": \"https://kept.example.com/callback\"}]}" | jq -re .pk)
  echo "$icon" | base64 -d | api admin/file/ -F "file=@-;filename=kept.png;type=image/png" -F name=kept.png >/dev/null
  json core/applications/ --data "{\"name\": \"Kept app\", \"slug\": \"kept\", \"provider\": $provider, \"meta_icon\": \"kept.png\"}" >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }
  image=$(api core/applications/@accessible/ | jq -re '.results[] | select(.name == "Kept app") | .meta_icon_url') || { echo "the application is gone" >&2; exit 1; }
  path=${image#*://*/}
  [ "$(curl -fsS -m 30 "$url/${path#/}" | base64 -w 0)" = "$icon" ] || { echo "its icon is gone: $image" >&2; exit 1; }
  token || { echo "it cannot sign in with its secret" >&2; exit 1; }
  ;;
esac
