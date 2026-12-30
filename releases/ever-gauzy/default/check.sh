#!/bin/sh
# A tag and a picture in the media gallery, added by the first administrator through the app's own API.
set -eu
email=$(docker exec "$3-ever-gauzy-api-1" printenv DEMO_SUPER_ADMIN_EMAIL)
password=$(docker exec "$3-ever-gauzy-api-1" printenv DEMO_SUPER_ADMIN_PASSWORD)
# The API is a second service, which the domain sends /api and /public to.
url=http://$(docker inspect "$3-ever-gauzy-api-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):3000
photo=$(mktemp)
trap 'rm -f "$photo"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$photo"
json="Content-Type: application/json"
# Only five logins a minute are allowed.
login() {
  for _ in $(seq 8); do
    reply=$(curl -sS -m 60 -H "$json" "$url/api/auth/login" --data "{\"email\": \"$email\", \"password\": \"$1\"}")
    [ "$(echo "$reply" | jq -r '.statusCode // empty')" = 429 ] || break
    sleep 10
  done
  echo "$reply"
}
session=$(login "$password")
token=$(echo "$session" | jq -re .token) || { echo "cannot log in: $session" >&2; exit 1; }
known=$(login admin)
echo "$known" | jq -e '.statusCode == 401' >/dev/null || { echo "the well-known password is not refused: $(echo "$known" | cut -c 1-100)" >&2; exit 1; }
tenant=$(echo "$session" | jq -re '.user.tenantId // .user.tenant.id')
api() {
  path=$1
  shift
  curl --fail-with-body -sS -g -m 60 -H "Authorization: Bearer $token" -H "Tenant-Id: $tenant" -H "Organization-Id: ${organization:-}" "$url/api/$path" "$@"
}
memberships=$(api "user-organization?where[tenantId]=$tenant&where[userId]=$(echo "$session" | jq -re .user.id)") || true
organization=$(echo "$memberships" | jq -re '.items | sort_by(.organizationId)[0].organizationId') || { echo "there is no organization: $memberships" >&2; exit 1; }
where="where[tenantId]=$tenant&where[organizationId]=$organization"
case $1 in
seed)
  api tags -H "$json" --data "{\"name\": \"Kept tag\", \"description\": \"Kept text\", \"color\": \"#123456\", \"tenantId\": \"$tenant\", \"organizationId\": \"$organization\"}" >/dev/null
  api image-assets/upload/kept -F "file=@$photo;filename=kept.png;type=image/png" -F "tenantId=$tenant" -F "organizationId=$organization" >/dev/null
  ;;
verify)
  api "tags?$where" | jq -e 'any(.items[]; .name == "Kept tag" and .description == "Kept text" and .color == "#123456")' >/dev/null || { echo "the tag is gone" >&2; exit 1; }
  file=$(api "image-assets?$where" | jq -re '[.items[] | select(.url | contains("uploads/kept/"))][0].url') || { echo "the picture is gone" >&2; exit 1; }
  curl -fsS -m 30 "$url/public/$file" | cmp -s - "$photo" || { echo "the picture lost its file: $file" >&2; exit 1; }
  ;;
esac
