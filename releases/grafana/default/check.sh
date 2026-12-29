#!/bin/sh
# A data source with a password and a dashboard that uses it, through the app's own API.
set -eu
password=$(docker exec "$3-grafana-1" printenv GF_SECURITY_ADMIN_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  api datasources --data '{
    "uid": "kept", "name": "Kept source", "type": "prometheus", "access": "proxy", "url": "http://prometheus.invalid",
    "basicAuth": true, "basicAuthUser": "keeper", "secureJsonData": {"basicAuthPassword": "kept"}
  }' >/dev/null
  api dashboards/db --data '{"dashboard": {
    "uid": "kept", "title": "Kept dashboard",
    "panels": [{"id": 1, "type": "timeseries", "title": "Kept panel", "gridPos": {"x": 0, "y": 0, "w": 12, "h": 8}, "datasource": {"type": "prometheus", "uid": "kept"}}]
  }}' >/dev/null
  ;;
verify)
  api datasources/uid/kept | jq -e '.name == "Kept source" and .secureJsonFields.basicAuthPassword' >/dev/null || { echo "the data source is gone" >&2; exit 1; }
  api dashboards/uid/kept | jq -e '.dashboard.title == "Kept dashboard" and .dashboard.panels[0].title == "Kept panel"' >/dev/null ||
    { echo "the dashboard is gone" >&2; exit 1; }
  ;;
esac
