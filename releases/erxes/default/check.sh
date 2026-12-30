#!/bin/sh
# The first owner, a customer with an uploaded picture, and a deal on a sales board, read back signed in.
set -eu
url=$2/gateway
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
ask() {
  web graphql -H "Content-Type: application/json" --data "$(jq -n --arg query "$1" '{$query}')" >"$work/answer" || { cat "$work/answer" >&2; exit 1; }
  jq -ce 'if .errors then error(.errors[0].message) else .data end' "$work/answer"
}
if [ "$1" = seed ]; then
  # The gateway answers before it knows every service.
  for _ in $(seq 60); do
    (ask '{ __type(name: "SalesBoard") { name } }' | grep -q SalesBoard) 2>/dev/null && break
    sleep 2
  done
  ask 'mutation { usersCreateOwner(email: "keeper@example.com", password: "Kept-by-Deplo-2026", firstName: "Keeper", purpose: "Kept", subscribeEmail: false) }' >/dev/null
fi
for _ in $(seq 30); do
  (ask 'mutation { login(email: "keeper@example.com", password: "Kept-by-Deplo-2026") }') >/dev/null 2>"$work/error" && break
  # A wrong password stays wrong.
  if [ "$1" = verify ] && jq -e .errors "$work/answer" >/dev/null 2>&1; then break; fi
  sleep 2
done
ask '{ currentUser { email } }' 2>/dev/null | grep -q keeper@example.com || { echo "cannot log in: $(cat "$work/error")" >&2; exit 1; }
case $1 in
seed)
  echo "$png" | base64 -d >"$work/kept.png"
  picture=$(web upload-file -F "file=@$work/kept.png;type=image/png")
  ask "mutation { customersAdd(state: \"customer\", firstName: \"Kept customer\", primaryEmail: \"kept@example.com\", avatar: \"$picture\") { _id } }" >/dev/null
  board=$(ask 'mutation { salesBoardsAdd(name: "Kept board") { _id } }' | jq -re .salesBoardsAdd._id)
  pipeline=$(ask "mutation { salesPipelinesAdd(name: \"Kept pipeline\", boardId: \"$board\", visibility: \"public\", stages: [{_id: \"kept\", name: \"Kept stage\", type: \"deal\"}]) { _id } }" | jq -re .salesPipelinesAdd._id)
  stage=$(ask "{ salesStages(pipelineId: \"$pipeline\") { _id } }" | jq -re '.salesStages[0]._id')
  ask "mutation { dealsAdd(name: \"Kept deal\", stageId: \"$stage\", description: \"Kept text\") { _id } }" >/dev/null
  ;;
verify)
  picture=$(ask '{ customers(searchValue: "kept@example.com") { list { firstName avatar } } }' | jq -re '.customers.list[] | select(.firstName == "Kept customer") | .avatar') || { echo "the customer is gone" >&2; exit 1; }
  [ "$(web read-file -G --data-urlencode "key=${picture##*key=}" | base64 -w 0)" = "$png" ] || { echo "the picture is gone: $picture" >&2; exit 1; }
  ask '{ deals { list { name description } } }' | jq -e 'any(.deals.list[]; .name == "Kept deal" and .description == "Kept text")' >/dev/null || { echo "the deal is gone" >&2; exit 1; }
  # Browsers load each plugin's interface by version: it must be the one of the running servers.
  version=$(docker inspect -f '{{.Config.Image}}' "$3-gateway-1" | sed 's/@.*//; s/.*://')
  for _ in $(seq 30); do
    web get-frontend-plugins >"$work/plugins" && jq -e --arg version "/$version/" 'length > 0 and all(.[]; .entry | contains($version))' "$work/plugins" >/dev/null && exit 0
    sleep 2
  done
  echo "the interface is not version $version: $(cat "$work/plugins")" >&2
  exit 1
  ;;
esac
