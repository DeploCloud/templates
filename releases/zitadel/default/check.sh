#!/bin/sh
# An account and an application it signs in to, through the app's own API and sign-in service.
set -eu
url=$2
site=https://app.example.com
web() {
  path=${1#"$site"}
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url$path" "$@"
}
api() {
  path=$1
  shift
  web "$path" -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$@"
}
# What the sign-in page does: enter <user> <password> <client id> <where it goes back to>.
enter() {
  user=$1 password=$2 client=$3 back=$4
  code=kept-kept-kept-kept-kept-kept-kept-kept-kept
  challenge=$(printf %s "$code" | openssl dgst -sha256 -binary | base64 | tr '+/' '-_' | tr -d '=')
  page=$(web /oauth/v2/authorize -G -o /dev/null -w '%{redirect_url}' -d "client_id=$client" --data-urlencode "redirect_uri=$back" -d response_type=code \
    --data-urlencode "scope=openid email urn:zitadel:iam:org:project:id:zitadel:aud" -d "code_challenge=$challenge" -d code_challenge_method=S256)
  token=$pat
  session=$(jq -n --arg user "$user" --arg password "$password" '{checks: {user: {loginName: $user}, password: {password: $password}}}' | api /v2/sessions --data @- | jq -ce '{session: {sessionId, sessionToken}}') ||
    { echo "$user cannot log in" >&2; exit 1; }
  answer=$(api "/v2/oidc/auth_requests/${page##*authRequest=}" --data "$session" | jq -re .callbackUrl)
  answer=${answer#*code=}
  token=$(web /oauth/v2/token -d grant_type=authorization_code --data-urlencode "code=$(printf %b "$(echo "${answer%%&*}" | sed 's/%/\\x/g')")" --data-urlencode "redirect_uri=$back" -d "client_id=$client" -d "code_verifier=$code" |
    jq -re .access_token) || { echo "$user cannot enter the application" >&2; exit 1; }
}
pat=$(docker exec "$3-zitadel-login-1" cat /zitadel/bootstrap/login-client.pat)
settings=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$3-zitadel-1")
enter "$(echo "$settings" | sed -n 's/^ZITADEL_ADMIN_USERNAME=//p')" "$(echo "$settings" | sed -n 's/^ZITADEL_ADMIN_PASSWORD=//p')" \
  "$(web /ui/console/assets/environment.json | jq -re .clientid)" "$site/ui/console/auth/callback"
case $1 in
seed)
  api /v2/users/human --data '{
    "username": "keeper", "profile": {"givenName": "Keeper", "familyName": "Kept"}, "email": {"email": "keeper@example.com", "isVerified": true},
    "password": {"password": "Kept-by-Deplo-2026", "changeRequired": false}
  }' >/dev/null
  project=$(api /management/v1/projects --data '{"name": "Kept project"}' | jq -re .id)
  api "/management/v1/projects/$project/apps/oidc" --data '{
    "name": "Kept application", "redirectUris": ["https://kept.example.com/back"], "responseTypes": ["OIDC_RESPONSE_TYPE_CODE"], "grantTypes": ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"],
    "appType": "OIDC_APP_TYPE_USER_AGENT", "authMethodType": "OIDC_AUTH_METHOD_TYPE_NONE"
  }' >/dev/null
  ;;
verify)
  project=$(api /management/v1/projects/_search --data '{}' | jq -re '.result[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  client=$(api "/management/v1/projects/$project/apps/_search" --data '{}' | jq -re '.result[] | select(.name == "Kept application") | .oidcConfig.clientId') || { echo "the application is gone" >&2; exit 1; }
  enter keeper Kept-by-Deplo-2026 "$client" https://kept.example.com/back
  api /oidc/v1/userinfo | jq -e '.email == "keeper@example.com"' >/dev/null || { echo "the account lost its address" >&2; exit 1; }
  ;;
esac
