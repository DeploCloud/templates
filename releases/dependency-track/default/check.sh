#!/bin/sh
# A project from an uploaded bill of materials, and a notification that sends a stored secret to a stand-in.
set -eu
api=http://$(docker inspect "$3-dependency-track-apiserver-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):8080/api
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
login() { curl -fsS -m 30 "$api/v1/user/login" --data-urlencode username=admin --data-urlencode "password=$1"; }
password=$(docker inspect "$3-dependency-track-setup-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ADMIN_PASSWORD=//p')
token=
# That service replaces the known password a moment after the first start.
for _ in $(seq 60); do
  token=$(login "$password" 2>/dev/null) && break
  sleep 2
done
[ -n "$token" ] || { echo "cannot log in" >&2; exit 1; }
! login admin >/dev/null 2>&1 || { echo "it lets in admin with the known password" >&2; exit 1; }
call() {
  path=$1
  shift
  curl -sS --fail-with-body -m 30 -H "Authorization: Bearer $token" -H "Content-Type: ${type:-application/json}" "$api/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
case $1 in
seed)
  bom=$(printf '{"bomFormat": "CycloneDX", "specVersion": "1.5", "version": 1, "components": [{"type": "library", "name": "kept-library", "version": "1.2.3", "purl": "pkg:npm/kept-library@1.2.3"}]}' | base64 -w 0)
  upload=$(call v1/bom -X PUT --data "{\"projectName\": \"Kept project\", \"projectVersion\": \"1.0\", \"autoCreate\": true, \"bom\": \"$bom\"}" | jq -re .token)
  for _ in $(seq 60); do
    call "v1/event/token/$upload" | jq -e '.processing == false' >/dev/null && break
    sleep 2
  done
  call v2/secrets --data '{"name": "KEPT", "description": "Kept text", "value": "kept-secret"}' >/dev/null
  publisher=$(call v1/notification/publisher | jq -re '.[] | select(.name | test("webhook"; "i")) | .uuid')
  rule=$(call v1/notification/rule -X PUT --data "{\"name\": \"Kept rule\", \"scope\": \"PORTFOLIO\", \"level\": \"INFORMATIONAL\", \"publisher\": {\"uuid\": \"$publisher\"}}" | jq -re .uuid)
  call v1/notification/rule --data "{\"uuid\": \"$rule\", \"name\": \"Kept rule\", \"enabled\": true, \"notifyChildren\": true, \"logSuccessfulPublish\": true, \"scope\": \"PORTFOLIO\", \"level\": \"INFORMATIONAL\", \"notifyOn\": [\"NEW_VULNERABILITY\"],
    \"publisherConfig\": \"{\\\"destinationUrl\\\": \\\"http://dependency-track-db:9999/\\\", \\\"authHeaderName\\\": \\\"X-Kept\\\", \\\"authHeaderValue\\\": \\\"KEPT\\\"}\"}" >/dev/null
  ;;
verify)
  project=$(call "v1/project/lookup?name=Kept%20project&version=1.0" | jq -re .uuid) || { echo "the project is gone" >&2; exit 1; }
  call "v1/component/project/$project" | jq -e 'any(.[]; .name == "kept-library" and .version == "1.2.3")' >/dev/null || { echo "its component is gone" >&2; exit 1; }
  rule=$(call v1/notification/rule | jq -re '.[] | select(.name == "Kept rule") | .uuid') || { echo "the rule is gone" >&2; exit 1; }
  docker exec "$3-dependency-track-db-1" timeout 60 nc -l -p 9999 -e sh -c 'while read -r line && [ ${#line} -gt 1 ]; do echo "$line" >&2; done; printf "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"' >"$work/request" 2>&1 &
  sleep 2
  type=application/x-www-form-urlencoded
  call "v1/notification/publisher/test/$rule" -X POST >/dev/null
  wait || true
  grep -qi '^X-Kept: kept-secret' "$work/request" || { echo "its secret is gone: $(cat "$work/request")" >&2; exit 1; }
  ;;
esac
