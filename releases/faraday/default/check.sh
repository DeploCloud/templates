#!/bin/sh
# A workspace with a host, a vulnerability with its evidence file and a credential, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-faraday-1" printenv FARADAY_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/_api/$path" "$@"
}
json="Content-Type: application/json"
for _ in $(seq 20); do
  api login -H "$json" --data "{\"email\": \"faraday\", \"password\": \"$password\"}" >/dev/null 2>&1 && break
  sleep 2
done
csrf=$(api session | jq -re .csrf_token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api v3/ws -H "$json" --data '{"name": "kept", "description": "Kept workspace"}' >/dev/null
  # The token is signed with a key the app made for itself.
  token=$(api v3/token | jq -re .)
  host=$(api v3/ws/kept/hosts -H "$json" --data "{\"ip\": \"192.0.2.7\", \"os\": \"Kept system\", \"description\": \"$token\"}" | jq -re .id)
  vuln=$(api v3/ws/kept/vulns -H "$json" --data "{\"name\": \"Kept vulnerability\", \"desc\": \"Kept text\", \"severity\": \"high\", \"type\": \"Vulnerability\", \"parent\": $host, \"parent_type\": \"Host\", \"refs\": [], \"policyviolations\": []}" | jq -re ._id)
  printf 'Kept file' | api "v3/ws/kept/vulns/$vuln/attachment" --form-string "csrf_token=$csrf" -F "file=@-;filename=kept.txt;type=text/plain" >/dev/null
  api v3/ws/kept/credential -H "$json" --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "endpoint": "192.0.2.7"}' >/dev/null
  ;;
verify)
  api v3/ws/kept >/dev/null || { echo "the workspace is gone" >&2; exit 1; }
  vuln=$(api v3/ws/kept/vulns | jq -re '.vulnerabilities[].value | select(.name == "Kept vulnerability" and .desc == "Kept text" and .severity == "high") | ._id') || { echo "the vulnerability is gone" >&2; exit 1; }
  [ "$(api "v3/ws/kept/vulns/$vuln/attachment/kept.txt")" = "Kept file" ] || { echo "its evidence is gone" >&2; exit 1; }
  api v3/ws/kept/credential | jq -e '[.. | objects | select(.username? == "keeper" and .password? == "Kept-by-Deplo-2026")] | length > 0' >/dev/null || { echo "the credential is gone" >&2; exit 1; }
  token=$(api v3/ws/kept/hosts | jq -re '.rows[].value | select(.ip == "192.0.2.7") | .description') || { echo "the host is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: Token $token" "$url/_api/v3/ws/kept" >/dev/null || { echo "the API token does not work any more" >&2; exit 1; }
  ;;
esac
