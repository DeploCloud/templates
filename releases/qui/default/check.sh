#!/bin/sh
# An account, a downloader with its password, and a Radarr whose API key is sent to a stand-in when it is tested.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Content-Type: application/json" -H "X-Requested-With: XMLHttpRequest" "$url/api/$path" "$@"
}
touch "$work/jar"
case $1 in
seed)
  api auth/setup --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  api instances --data '{"name": "Kept downloader", "host": "http://127.0.0.1:9998", "username": "keeper", "password": "kept-secret"}' >/dev/null
  api arr/instances --data '{"type": "radarr", "name": "Kept Radarr", "base_url": "http://127.0.0.1:9999", "api_key": "kept-secret", "enabled": true, "priority": 1, "timeout_seconds": 15}' >/dev/null
  ;;
verify)
  api auth/login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  api instances | jq -e 'any(.[]; .name == "Kept downloader" and .username == "keeper" and .hasDecryptionError == false)' >/dev/null || { echo "the downloader is gone" >&2; exit 1; }
  id=$(api arr/instances | jq -re '.[] | select(.name == "Kept Radarr") | .id') || { echo "the Radarr is gone" >&2; exit 1; }
  docker exec "$3-qui-1" timeout 30 nc -l -p 9999 -e sh -c 'while read -r line && [ ${#line} -gt 1 ]; do echo "$line" >&2; done; printf "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 20\r\nConnection: close\r\n\r\n{\"appName\":\"Radarr\"}"' >"$work/request" 2>&1 &
  sleep 2
  api "arr/instances/$id/test" -X POST >"$work/answer"
  wait || true
  grep -qi '^X-Api-Key: kept-secret' "$work/request" || { echo "its API key is gone: $(cat "$work/answer" "$work/request")" >&2; exit 1; }
  ;;
esac
