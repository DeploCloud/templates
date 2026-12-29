#!/bin/sh
# The first administrator, an API, an application that gets tokens for it and a user, through the console's own API.
set -eu
url=$2
back=https://app.example.com/console/callback
management=https://default.logto.app/api
# The sign-in pages are a second port of the same service.
auth=http://$(docker inspect "$3-logto-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):3001
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=${1#https://app.example.com}
  shift
  curl --fail-with-body -sS -m 30 -b "$jar" -c "$jar" -H "X-Forwarded-Host: app.example.com" -H "X-Forwarded-Proto: https" "$url$path" "$@"
}
json() {
  path=$1
  shift
  web "/api/experience$path" -H "Content-Type: application/json" "$@"
}
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 30 -H "Host: auth.app.example.com" -H "X-Forwarded-Proto: https" -H "Authorization: Bearer ${token:-}" "$auth$path" "$@"
}
send() {
  path=$1
  shift
  api "/api/$path" -H "Content-Type: application/json" "$@"
}
# Signs in to the console like a browser: enter Register new-password-identity, or enter SignIn password.
enter() {
  code=Kept-by-Deplo-2026-Kept-by-Deplo-2026-Kept-by-Deplo
  challenge=$(printf '%s' "$code" | openssl dgst -sha256 -binary | openssl base64 -A | tr '+/' '-_' | tr -d '=')
  web /oidc/auth -G -o /dev/null -d client_id=admin-console -d response_type=code -d state=kept -d prompt=consent -d code_challenge_method=S256 -d "code_challenge=$challenge" \
    --data-urlencode "redirect_uri=$back" --data-urlencode "resource=$management" --data-urlencode "scope=openid offline_access profile all"
  json "" -X PUT --data "{\"interactionEvent\": \"$1\"}"
  proof=$(json "/verification/$2" --data '{"identifier": {"type": "username", "value": "keeper"}, "password": "Kept-by-Deplo-2026"}') || { echo "cannot log in: $proof" >&2; exit 1; }
  json /identification --data "{\"verificationId\": \"$(echo "$proof" | jq -re .verificationId)\"}"
  next=$(json /submit -X POST | jq -re .redirectTo)
  for _ in 1 2 3 4 5; do
    case $next in "$back"*) break ;; esac
    next=$(web "$next" -o /dev/null -w '%{redirect_url}' | sed "s|^$url|https://app.example.com|")
  done
  token=$(web /oidc/token -d grant_type=authorization_code -d client_id=admin-console -d "code_verifier=$code" --data-urlencode "redirect_uri=$back" \
    --data-urlencode "resource=$management" --data-urlencode "code=$(echo "$next" | sed -n 's/.*[?&]code=\([^&]*\).*/\1/p')" | jq -re .access_token) ||
    { echo "cannot log in: $next" >&2; exit 1; }
}
case $1 in
seed)
  enter Register new-password-identity
  send resources --data '{"name": "Kept API", "indicator": "https://kept.example.com"}' >/dev/null
  made=$(send applications --data '{"name": "Kept app", "type": "MachineToMachine", "oidcClientMetadata": {"redirectUris": [], "postLogoutRedirectUris": []}}')
  # The application's secret, as another service would hold it, is its own description.
  id=$(echo "$made" | jq -re .id)
  send "applications/$id" -X PATCH --data "{\"description\": \"$(send "applications/$id/secrets" | jq -re '.[0].value')\"}" >/dev/null
  send users --data '{"username": "kept", "password": "Kept-by-Deplo-2026", "name": "Kept user"}' >/dev/null
  ;;
verify)
  enter SignIn password
  app=$(api /api/applications | jq -ce '.[] | select(.name == "Kept app")') || { echo "the application is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Host: auth.app.example.com" -H "X-Forwarded-Proto: https" "$auth/oidc/token" -u "$(echo "$app" | jq -re '.id + ":" + .description')" \
    -d grant_type=client_credentials --data-urlencode resource=https://kept.example.com | jq -e .access_token >/dev/null || { echo "the application gets no token any more" >&2; exit 1; }
  user=$(api "/api/users?search=kept" | jq -re '.[] | select(.name == "Kept user") | .id') || { echo "the user is gone" >&2; exit 1; }
  send "users/$user/password/verify" --data '{"password": "Kept-by-Deplo-2026"}' || { echo "the user cannot log in any more" >&2; exit 1; }
  ;;
esac
