#!/bin/sh
# The admin account and a project with a secret, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 ${token:+-H "Authorization: Bearer $token"} -H "Content-Type: application/json" "$url/api/$path" "$@"
}
login() {
  token=$(api v3/auth/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .accessToken) || { echo "cannot log in" >&2; exit 1; }
  organization=$(api v1/organization | jq -re '.organizations[] | select(.name == "Kept organization") | .id') || { echo "the organization is gone" >&2; exit 1; }
  token=$(api v3/auth/select-organization --data "{\"organizationId\": \"$organization\"}" | jq -re .token)
}
case $1 in
seed)
  api v1/admin/signup --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "firstName": "Keeper", "organizationName": "Kept organization"}' >/dev/null
  login
  project=$(api v1/projects --data '{"projectName": "Kept project"}' | jq -re .project.id)
  api v4/secrets/KEPT_KEY --data "{\"projectId\": \"$project\", \"environment\": \"dev\", \"secretValue\": \"kept-secret\", \"secretComment\": \"Kept text\"}" >/dev/null
  ;;
verify)
  login
  project=$(api v1/projects | jq -re '.projects[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  api "v4/secrets/KEPT_KEY?projectId=$project&environment=dev" | jq -e '.secret | .secretValue == "kept-secret" and .secretComment == "Kept text"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
