#!/bin/sh
# Two samples of a metric, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-victoriametrics-1" printenv VM_AUTH_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/$path" "$@"
}
case $1 in
seed)
  now=$(date +%s)
  printf 'kept_total{user="keeper"} 20 %s000\nkept_total{user="keeper"} 26 %s000\n' $((now - 7200)) $((now - 3600)) | api api/v1/import/prometheus --data-binary @-
  # What it just took is not in its answers yet.
  api internal/force_flush -X POST
  ;;
verify)
  api api/v1/export -G --data-urlencode 'match[]=kept_total{user="keeper"}' | jq -es 'map(.values[]) | sort == [20, 26]' >/dev/null || { echo "the metric is gone" >&2; exit 1; }
  ;;
esac
