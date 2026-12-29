#!/bin/sh
# A realm with a user, a group and an application, through the app's own API. The user signs in to the application.
set -eu
url=$2
password=$(docker exec "$3-keycloak-1" printenv KC_BOOTSTRAP_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Forwarded-Proto: https" -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
json="Content-Type: application/json"
token=$(api realms/master/protocol/openid-connect/token -d grant_type=password -d client_id=admin-cli -d username=admin --data-urlencode "password=$password" | jq -re .access_token) ||
  { echo "the admin cannot log in" >&2; exit 1; }
case $1 in
seed)
  api admin/realms -H "$json" --data '{
    "realm": "kept", "enabled": true, "displayName": "Kept realm",
    "groups": [{"name": "Kept group"}],
    "clients": [{"clientId": "kept-app", "secret": "kept-secret", "publicClient": false, "directAccessGrantsEnabled": true, "redirectUris": ["https://kept.example.com/*"]}],
    "users": [{"username": "keeper", "email": "keeper@example.com", "emailVerified": true, "firstName": "Keeper", "lastName": "Kept", "enabled": true, "groups": ["Kept group"],
      "credentials": [{"type": "password", "value": "Kept-by-Deplo-2026"}]}]
  }'
  ;;
verify)
  api admin/realms/kept | jq -e '.displayName == "Kept realm"' >/dev/null || { echo "the realm is gone" >&2; exit 1; }
  user=$(api "admin/realms/kept/users?username=keeper&exact=true" | jq -re '.[0].id') || { echo "the user is gone" >&2; exit 1; }
  api "admin/realms/kept/users/$user/groups" | jq -e '.[0].name == "Kept group"' >/dev/null || { echo "the user left the group" >&2; exit 1; }
  token=$(api realms/kept/protocol/openid-connect/token -d grant_type=password -d scope=openid -d client_id=kept-app -d client_secret=kept-secret -d username=keeper -d password=Kept-by-Deplo-2026 | jq -re .access_token) ||
    { echo "the user cannot sign in to the application" >&2; exit 1; }
  api realms/kept/protocol/openid-connect/userinfo | jq -e '.email == "keeper@example.com"' >/dev/null || { echo "the user lost the address" >&2; exit 1; }
  ;;
esac
