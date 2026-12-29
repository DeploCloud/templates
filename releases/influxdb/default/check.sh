#!/bin/sh
# The first setup, a measurement, a dashboard and a stored secret, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/api/v2/$path" "$@"
}
json="Content-Type: application/json"
login() { api signin -X POST -u keeper:Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }; }
flux() { api "query?org=kept" -H "Content-Type: application/vnd.flux" --data "$1"; }
case $1 in
seed)
  org=$(api setup -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "org": "kept", "bucket": "kept", "retentionPeriodSeconds": 0}' | jq -re .org.id)
  login
  api "write?org=kept&bucket=kept&precision=s" --data-binary 'kept,room=Kept\ room value=42.5 1767225600'
  api dashboards -H "$json" --data "{\"orgID\": \"$org\", \"name\": \"Kept dashboard\", \"description\": \"Kept text\"}" >/dev/null
  api "orgs/$org/secrets" -X PATCH -H "$json" --data '{"KEPT_KEY": "kept-secret"}'
  ;;
verify)
  login
  flux 'from(bucket: "kept") |> range(start: 2025-01-01T00:00:00Z) |> filter(fn: (r) => r._measurement == "kept")' | grep "Kept room" | grep -q "42.5" || { echo "the measurement is gone" >&2; exit 1; }
  api dashboards | jq -e '.dashboards[] | select(.name == "Kept dashboard" and .description == "Kept text")' >/dev/null || { echo "the dashboard is gone" >&2; exit 1; }
  flux 'import "array"
import "influxdata/influxdb/secrets"
array.from(rows: [{kept: secrets.get(key: "KEPT_KEY")}])' | grep -q "kept-secret" || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
