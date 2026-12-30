#!/bin/sh
# A server with its password, the key it signs in with, the logo, and a user who may open the server, through the app's own API.
set -eu
url=$2
password=$(docker inspect "$3-warpgate-setup-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^WARPGATE_ADMIN_PASSWORD=//p')
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/@warpgate/$path" "$@"
}
login() {
  : >"$jar"
  api api/auth/login --json "{\"username\": \"$1\", \"password\": \"$2\"}" >/dev/null || { echo "$1 cannot log in" >&2; exit 1; }
}
logo=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
login admin "$password"
case $1 in
seed)
  role=$(api admin/api/roles --json '{"name": "Kept role"}' | jq -re .id)
  user=$(api admin/api/users --json '{"username": "keeper"}' | jq -re .id)
  api "admin/api/users/$user/credentials/passwords" --json '{"password": "Kept-by-Deplo-2026"}' >/dev/null
  api "admin/api/users/$user/roles/$role" --json '{}' >/dev/null
  key=$(api admin/api/ssh/own-keys/generate --json '{"label": "Kept key", "kind": "Ed25519"}' | jq -re .public_key)
  target=$(api admin/api/targets --json "{\"name\": \"kept-server\", \"description\": \"$key\", \"ticket_requests_disabled\": false, \"ticket_require_approval\": false, \"require_approval\": false,
    \"options\": {\"kind\": \"Ssh\", \"host\": \"kept.example.com\", \"port\": 22, \"username\": \"kept\", \"allow_insecure_algos\": false, \"auth\": {\"kind\": \"Password\", \"password\": \"kept-secret\"}}}" | jq -re .id)
  api "admin/api/targets/$target/roles/$role" -X POST >/dev/null
  api admin/api/parameters/logo -X PUT --json "{\"logo\": \"data:image/png;base64,$logo\"}" >/dev/null
  ;;
verify)
  target=$(api admin/api/targets | jq -ce '.[] | select(.name == "kept-server")') || { echo "the server is gone" >&2; exit 1; }
  printf '%s' "$target" | jq -e '.options.auth.password == "kept-secret"' >/dev/null || { echo "its password is gone: $target" >&2; exit 1; }
  key=$(api admin/api/ssh/own-keys | jq -re '.[] | select(.label == "Kept key") | .public_key') || { echo "the key is gone" >&2; exit 1; }
  [ "$(printf '%s' "$target" | jq -r .description)" = "$key" ] || { echo "the key is another one now" >&2; exit 1; }
  [ "$(api api/logo | base64 -w 0)" = "$logo" ] || { echo "the logo is gone" >&2; exit 1; }
  login keeper Kept-by-Deplo-2026
  api api/targets | jq -e 'any(.[]; .name == "kept-server")' >/dev/null || { echo "the user may no longer open the server" >&2; exit 1; }
  ;;
esac
