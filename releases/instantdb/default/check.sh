#!/bin/sh
# An app with a row, a user and a file, and the key that signs its webhooks, through the app's own API. The app is one
# without an account, because the sign-in code comes by mail; its address and token are noted next to the server's own keys.
set -eu
[ "$1" != inputs ] || { printf 'RESEND_TOKEN=re_Kept_by_Deplo_2026\nEMAIL_SENDER=keeper@example.com\n'; exit; }
server=$3-instantdb-server-1
note=/app/resources/config/kept.json
# The backend and the files are services of their own: the domains send their paths there.
ip() { docker inspect "$1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'; }
url=http://$(ip "$server"):8888
files=http://$(ip "$3-instantdb-s3-1"):9000
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Content-Type: application/json" -H "app-id: ${app:-}" -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
curl -fsSL -m 60 "$2/" | grep -qi instant || { echo "the page is not the app's" >&2; exit 1; }
signer=$(api .well-known/webhooks/jwks.json | jq -Sce .)
case $1 in
seed)
  created=$(api dash/apps/ephemeral --data '{"title": "Kept app"}')
  app=$(echo "$created" | jq -re .app.id)
  token=$(echo "$created" | jq -re '.app["admin-token"]')
  jq -n --arg app "$app" --arg token "$token" --arg signer "$signer" '{$app, $token, $signer}' | docker exec -i "$server" sh -c "cat >$note"
  api admin/transact --data '{"steps": [["update", "kept", "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01", {"text": "Kept text"}]]}' >/dev/null
  api admin/refresh_tokens --data '{"email": "keeper@example.com"}' >/dev/null
  curl -fsS -m 60 -X PUT -H "app-id: $app" -H "Authorization: Bearer $token" -H "path: kept.txt" -H "Content-Type: text/plain" "$url/admin/storage/upload" --data-binary "Kept file" >/dev/null
  ;;
verify)
  kept=$(docker exec "$server" cat "$note") || { echo "the app is gone" >&2; exit 1; }
  app=$(echo "$kept" | jq -re .app)
  token=$(echo "$kept" | jq -re .token)
  [ "$(echo "$kept" | jq -re .signer)" = "$signer" ] || { echo "webhooks are signed with another key" >&2; exit 1; }
  api admin/query --data '{"query": {"kept": {}}}' | jq -e '.kept[0].text == "Kept text"' >/dev/null || { echo "the row is gone" >&2; exit 1; }
  api "admin/users?email=keeper@example.com" | jq -e '.user.email == "keeper@example.com"' >/dev/null || { echo "the user is gone" >&2; exit 1; }
  link=$(api "admin/storage/signed-download-url?filename=kept.txt" | jq -re .data) || { echo "the file is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -H "Host: app.example.com" "$files/${link#*://*/}")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
