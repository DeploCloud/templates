#!/bin/sh
# A server with its password and a user who may open it, through the app's own API. The password everybody knows is refused.
set -eu
url=$2
password=$(docker inspect "$3-apache-guacamole-initdb-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ADMIN_PASSWORD=//p')
token() { curl -fsS -m 30 "$url/api/tokens" --data-urlencode "username=$1" --data-urlencode "password=$2" | jq -re .authToken; }
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Guacamole-Token: $token" -H "Content-Type: application/json" "$url/api/session/data/postgresql/$path" "$@"
}
for _ in $(seq 20); do
  token=$(token guacadmin "$password" 2>/dev/null) && break
  sleep 2
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  server=$(api connections --data '{"parentIdentifier": "ROOT", "name": "Kept server", "protocol": "ssh", "parameters": {"hostname": "kept.example.com", "port": "22", "username": "kept", "password": "kept-secret"}, "attributes": {}}' | jq -re .identifier)
  api users --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "attributes": {}}' >/dev/null
  api users/keeper/permissions -X PATCH --data "[{\"op\": \"add\", \"path\": \"/connectionPermissions/$server\", \"value\": \"READ\"}]"
  ;;
verify)
  ! token guacadmin guacadmin >/dev/null 2>&1 || { echo "the password everybody knows works" >&2; exit 1; }
  server=$(api connections | jq -re '.[] | select(.name == "Kept server") | .identifier') || { echo "the server is gone" >&2; exit 1; }
  api "connections/$server/parameters" | jq -e '.hostname == "kept.example.com" and .password == "kept-secret"' >/dev/null || { echo "its password is gone" >&2; exit 1; }
  token=$(token keeper Kept-by-Deplo-2026) || { echo "the user cannot log in" >&2; exit 1; }
  api connections | jq -e 'any(.[]; .name == "Kept server")' >/dev/null || { echo "the user may no longer open the server" >&2; exit 1; }
  ;;
esac
