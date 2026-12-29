#!/bin/sh
# The two location databases the owner puts in the app's folder, here the small samples of their maker, taken from GitHub.
# The other volumes hold public lists the app downloads again by itself.
set -eu
url=$2
myip=$3-myip-1
api() { curl -fsS -m 30 -H "Referer: https://app.example.com/" "$url/api/$1"; }
case $1 in
seed)
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  samples=https://raw.githubusercontent.com/maxmind/MaxMind-DB/198652905dcb054dc5f61814f9c150fa0a1460db/test-data
  curl -fsS -m 60 --retry 3 -o "$work/GeoLite2-City.mmdb" "$samples/GeoIP2-City-Test.mmdb"
  curl -fsS -m 60 --retry 3 -o "$work/GeoLite2-ASN.mmdb" "$samples/GeoLite2-ASN-Test.mmdb"
  docker cp "$work/." "$myip:/app/common/maxmind-db/"
  # It reads them when it starts.
  docker exec "$myip" pkill -f "^node --env-file-if-exists=.env --import" || true
  sleep 2
  docker exec -d "$myip" sh -c 'exec node --env-file-if-exists=.env --import ./sentry-instrument.js backend-server.js'
  for _ in $(seq 30); do
    api "maxmind?ip=81.2.69.142" >/dev/null 2>&1 && break
    sleep 2
  done
  ;;
verify)
  place=$(api "maxmind?ip=81.2.69.142") || { echo "the location databases are gone" >&2; exit 1; }
  echo "$place" | jq -e '.city == "London" and .country == "GB"' >/dev/null || { echo "they lost their content: $place" >&2; exit 1; }
  ;;
esac
