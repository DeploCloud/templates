#!/bin/sh
# A deployed flow that signs in to a second one with the password stored in its credentials.
set -eu
url=$2
password=$(docker exec "$3-node-red-1" printenv NODE_RED_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
token=$(api auth/token -d client_id=node-red-admin -d grant_type=password -d scope='*' -d username=admin --data-urlencode "password=$password" | jq -re .access_token) ||
  { echo "cannot log in" >&2; exit 1; }
answer() { curl -sS -m 30 "$url/kept"; }
want="Kept by Basic $(printf 'keeper:kept-secret' | base64)"
case $1 in
seed)
  api flows -H "Content-Type: application/json" -H "Node-RED-Deployment-Type: full" --data '[
    {"id": "kept000000000001", "type": "tab", "label": "Kept flow", "disabled": false, "info": "Kept text"},
    {"id": "kept000000000002", "type": "http in", "z": "kept000000000001", "name": "", "url": "/kept", "method": "get", "wires": [["kept000000000003"]]},
    {"id": "kept000000000003", "type": "http request", "z": "kept000000000001", "name": "", "method": "GET", "ret": "txt", "paytoqs": "ignore",
     "url": "http://127.0.0.1:1880/kept-door", "authType": "basic", "headers": [], "credentials": {"user": "keeper", "password": "kept-secret"}, "wires": [["kept000000000004"]]},
    {"id": "kept000000000004", "type": "function", "z": "kept000000000001", "name": "", "outputs": 1,
     "func": "msg.headers = {};\nmsg.payload = \"Kept by \" + msg.payload;\nreturn msg;", "wires": [["kept000000000005"]]},
    {"id": "kept000000000005", "type": "http response", "z": "kept000000000001", "name": "", "statusCode": "200", "headers": {}, "wires": []},
    {"id": "kept000000000006", "type": "http in", "z": "kept000000000001", "name": "", "url": "/kept-door", "method": "get", "wires": [["kept000000000007"]]},
    {"id": "kept000000000007", "type": "function", "z": "kept000000000001", "name": "", "outputs": 1,
     "func": "msg.payload = msg.req.headers.authorization;\nreturn msg;", "wires": [["kept000000000005"]]}
  ]' >/dev/null
  ;;
verify)
  api flows | jq -e 'any(.[]; .type == "tab" and .label == "Kept flow" and .info == "Kept text")' >/dev/null || { echo "the flow is gone" >&2; exit 1; }
  # The editor answers before the flows run.
  for _ in $(seq 15); do
    [ "$(answer)" != "$want" ] || exit 0
    sleep 2
  done
  echo "the flow does not answer with its password: $(answer)" >&2
  exit 1
  ;;
esac
