#!/bin/sh
# An account, an application it signs in to and an uploaded file, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
ask() {
  path=$1
  shift
  answer=$(curl -fsS -m 30 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/api/$path" "$@")
  echo "$answer" | jq -ce 'select(.status == "ok")' || { echo "$path: $answer" >&2; return 1; }
}
login() {
  ask login --data "{\"type\": \"login\", \"application\": \"$1\", \"organization\": \"$2\", \"username\": \"$3\", \"password\": \"$4\", \"signinMethod\": \"Password\"}" >/dev/null ||
    { echo "$3 cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  login app-built-in built-in admin "$(docker exec "$3-casdoor-1" printenv CASDOOR_ADMIN_PASSWORD)"
  ask add-organization --data '{"owner": "admin", "name": "kept", "displayName": "Kept organization", "passwordType": "bcrypt", "passwordOptions": ["AtLeast6"], "countryCodes": ["US"]}' >/dev/null
  ask add-application --data '{
    "owner": "admin", "name": "kept", "displayName": "Kept application", "organization": "kept", "cert": "cert-built-in", "clientId": "kept-app", "clientSecret": "kept-secret",
    "enablePassword": true, "signinMethods": [{"name": "Password", "displayName": "Password", "rule": "All"}], "grantTypes": ["password"], "tokenFormat": "JWT", "expireInHours": 168, "redirectUris": ["https://kept.example.com"]
  }' >/dev/null
  ask add-user --data '{"owner": "kept", "name": "keeper", "type": "normal-user", "displayName": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "signupApplication": "kept"}' >/dev/null
  ask add-provider --data '{"owner": "admin", "name": "kept", "displayName": "Kept files", "category": "Storage", "type": "Local File System", "domain": "https://app.example.com"}' >/dev/null
  printf 'Kept file' | ask "upload-resource?owner=kept&user=keeper&application=kept&tag=custom&provider=kept&fullFilePath=resource/kept/keeper/kept.txt" -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  login kept kept keeper Kept-by-Deplo-2026
  token=$(curl -fsS -m 30 "$url/api/login/oauth/access_token" -d grant_type=password -d client_id=kept-app -d client_secret=kept-secret -d username=keeper -d password=Kept-by-Deplo-2026 -d "scope=openid email")
  key=$(echo "$token" | jq -re '.access_token | select(length > 100)') || { echo "the account cannot sign in to the application: $token" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: Bearer $key" "$url/api/userinfo" | jq -e '.email == "keeper@example.com"' >/dev/null || { echo "the account lost its address" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/files/resource/kept/keeper/kept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
