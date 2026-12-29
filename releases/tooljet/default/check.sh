#!/bin/sh
# The first admin, an app, a secret and a database table with a row, through the app's own API. The secret comes back decrypted.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 120 -b "$jar" -c "$jar" -H "tj-workspace-id: ${workspace:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  workspace=$(api onboarding/setup-super-admin --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "workspaceName": "Kept workspace"}' | jq -re .current_organization_id)
  api apps --data '{"name": "Kept app", "type": "front-end"}' >/dev/null
  environment=$(api app-environments | jq -re '.environments[0].id')
  api organization-constants --data "{\"constant_name\": \"kept\", \"value\": \"kept-secret\", \"type\": \"Secret\", \"environments\": [\"$environment\"]}" >/dev/null
  table=$(api "tooljet-db/organizations/$workspace/table" --data '{"table_name": "kept", "foreign_keys": [], "columns": [
    {"column_name": "id", "data_type": "serial", "constraints_type": {"is_primary_key": true, "is_not_null": true, "is_unique": true}},
    {"column_name": "title", "data_type": "character varying", "constraints_type": {"is_primary_key": false, "is_not_null": false, "is_unique": false}}
  ]}' | jq -re .result.id)
  # Its REST server learns about the new table a moment later.
  for _ in $(seq 30); do
    api "tooljet-db/proxy/$table" >/dev/null 2>&1 && break
    sleep 2
  done
  api "tooljet-db/proxy/$table" --data '{"title": "Kept row"}' >/dev/null
  ;;
verify)
  workspace=$(api authenticate --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .current_organization_id) || { echo "cannot log in" >&2; exit 1; }
  api apps | jq -e 'any(.apps[]; .name == "Kept app")' >/dev/null || { echo "the app is gone" >&2; exit 1; }
  api "organization-constants/decrypted?type=Secret" | jq -e 'any(.constants[]; .name == "kept" and any(.values[]; .value == "kept-secret"))' >/dev/null ||
    { echo "the secret is gone" >&2; exit 1; }
  table=$(api "tooljet-db/organizations/$workspace/tables" | jq -re '.result[] | select(.table_name == "kept") | .id') || { echo "the table is gone" >&2; exit 1; }
  for _ in $(seq 30); do
    rows=$(api "tooljet-db/proxy/$table" 2>/dev/null) && break
    sleep 2
  done
  echo "${rows:-[]}" | jq -e 'any(.[]; .title == "Kept row")' >/dev/null || { echo "its row is gone" >&2; exit 1; }
  ;;
esac
