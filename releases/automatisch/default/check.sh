#!/bin/sh
# An account with a connection and its password, a flow that a webhook starts and one that runs every hour, through the app's own API.
set -eu
url=$2
project=$3
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: ${token:-}" -H "Content-Type: application/json" "$url/internal/api/v1/$path" "$@"
}
login() {
  token=$(api access-tokens --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .data.token) || { echo "cannot log in" >&2; exit 1; }
}
# flow <name> <trigger>: a published flow that starts with the trigger and writes a text.
flow() {
  flow=$(api flows -X POST | jq -re .data.id)
  api "flows/$flow" -X PATCH --data "{\"name\": \"$1\"}" >/dev/null
  steps=$(api "flows/$flow")
  first=$(echo "$steps" | jq -re '.data.steps[] | select(.type == "trigger") | .id')
  second=$(echo "$steps" | jq -re '.data.steps[] | select(.type == "action") | .id')
  api "steps/$first" -X PATCH --data "$2" >/dev/null
  api "steps/$first/continue-without-test" -X POST >/dev/null
  api "steps/$second" -X PATCH --data '{"appKey": "formatter", "key": "text", "parameters": {"transform": "capitalize", "input": "kept text"}}' >/dev/null
  api "steps/$second/continue-without-test" -X POST >/dev/null
  api "flows/$flow/status" -X PATCH --data '{"active": true}' >/dev/null
}
runs() { api executions | jq --arg flow "$1" '[.data[] | select(.flow.id == $flow and .status == "success")] | length'; }
# start <flow>: calls its webhook and waits until it ran once more.
start() {
  before=$(runs "$1")
  curl -fsS -m 30 -o /dev/null "$url/webhooks/flows/$1" -H "Content-Type: application/json" --data '{"kept": true}'
  for _ in $(seq 30); do
    [ "$(runs "$1")" -le "$before" ] || return 0
    sleep 2
  done
  echo "the flow does not run: $(api executions)" >&2
  exit 1
}
# works <connection>: a server that only lets the stored password in says the connection is good.
works() {
  docker exec "$project-automatisch-1" node -e '
    const good = "Basic " + Buffer.from("keeper:kept-secret").toString("base64");
    setTimeout(process.exit, 15000);
    require("http").createServer((req, res) => { res.statusCode = req.headers.authorization === good ? 200 : 401; res.end("{}"); }).listen(8099, "127.0.0.1")' &
  sleep 3
  api "connections/$1/verify" -X POST | jq -e .data.verified >/dev/null || { echo "the connection lost its password" >&2; exit 1; }
  wait
}
case $1 in
seed)
  api installation/users --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "fullName": "Keeper"}'
  login
  works "$(api apps/ntfy/connections --data '{"formattedData": {"serverUrl": "http://127.0.0.1:8099", "username": "keeper", "password": "kept-secret"}}' | jq -re .data.id)"
  flow "Kept hourly" '{"appKey": "scheduler", "key": "everyHour", "parameters": {"triggersOnWeekend": true}}'
  flow "Kept flow" '{"appKey": "webhook", "key": "catchRawWebhook", "parameters": {"workSynchronously": false}}'
  start "$flow"
  ;;
verify)
  login
  flow=$(api flows | jq -re '.data[] | select(.name == "Kept flow" and .active) | .id') || { echo "the flow is gone" >&2; exit 1; }
  [ "$(runs "$flow")" -gt 0 ] || { echo "the history of its runs is gone" >&2; exit 1; }
  start "$flow"
  run=$(api executions | jq -re --arg flow "$flow" '[.data[] | select(.flow.id == $flow)][0].id')
  api "executions/$run/execution-steps" | jq -e 'any(.data[]; .dataOut.output == "Kept Text")' >/dev/null || { echo "the flow lost its steps" >&2; exit 1; }
  api flows | jq -e 'any(.data[]; .name == "Kept hourly" and .active)' >/dev/null || { echo "the hourly flow is gone" >&2; exit 1; }
  [ "$(docker exec "$project-automatisch-redis-1" redis-cli zcard bull:flow:repeat)" -gt 0 ] || { echo "nothing will start the hourly flow" >&2; exit 1; }
  id=$(api apps/ntfy/connections | jq -re '.data[0].id') || { echo "the connection is gone" >&2; exit 1; }
  works "$id"
  ;;
esac
