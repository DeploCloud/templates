#!/bin/sh
# A namespace with a flag that is on for one group of users, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-flipt-auth-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/$path" "$@"
}
spaces=api/v2/environments/default/namespaces
# The gate answers before the app behind it does.
for _ in $(seq 30); do
  api $spaces >/dev/null 2>&1 && break
  sleep 1
done
revision() { api $spaces | jq -r .revision; }
rate() { api evaluate/v1/boolean --data "{\"namespaceKey\": \"kept\", \"flagKey\": \"kept-flag\", \"entityId\": \"keeper\", \"context\": {\"team\": \"$1\"}}" | jq -r .enabled; }
case $1 in
seed)
  api $spaces --data "{\"key\": \"kept\", \"name\": \"Kept namespace\", \"revision\": \"$(revision)\"}" >/dev/null
  api $spaces/kept/resources --data "{\"key\": \"kept-segment\", \"revision\": \"$(revision)\", \"payload\": {\"@type\": \"flipt.core.Segment\", \"key\": \"kept-segment\", \"name\": \"Kept segment\",
    \"match_type\": \"ALL_MATCH_TYPE\", \"constraints\": [{\"type\": \"STRING_COMPARISON_TYPE\", \"property\": \"team\", \"operator\": \"eq\", \"value\": \"kept\"}]}}" >/dev/null
  api $spaces/kept/resources --data "{\"key\": \"kept-flag\", \"revision\": \"$(revision)\", \"payload\": {\"@type\": \"flipt.core.Flag\", \"key\": \"kept-flag\", \"name\": \"Kept flag\", \"description\": \"Kept text\",
    \"type\": \"BOOLEAN_FLAG_TYPE\", \"enabled\": false, \"rollouts\": [{\"type\": \"SEGMENT_ROLLOUT_TYPE\", \"segment\": {\"value\": true, \"segments\": [\"kept-segment\"]}}]}}" >/dev/null
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/$spaces")" = 401 ] || { echo "it does not ask for the password" >&2; exit 1; }
  api $spaces/kept/resources/flipt.core.Flag/kept-flag | jq -e '.resource.payload | .name == "Kept flag" and .description == "Kept text"' >/dev/null || { echo "the flag is gone" >&2; exit 1; }
  for _ in $(seq 15); do
    [ "$(rate kept 2>/dev/null)" != true ] || break
    sleep 1
  done
  [ "$(rate kept) $(rate other)" = "true false" ] || { echo "the flag is not on for its group only: $(rate kept) $(rate other)" >&2; exit 1; }
  ;;
esac
