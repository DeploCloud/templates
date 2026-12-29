#!/bin/sh
# The first setup, then an account with a collection, a request in it and an environment, through the app's own API.
set -eu
url=$2/backend
app=$3-hoppscotch-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 30 -b "$work/jar" -c "$work/jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
gql() {
  answer=$(jq -n --arg query "$1" --argjson variables "${2:-{\}}" '{query: $query, variables: $variables}' | api graphql --data @-) || { echo "$answer" >&2; return 1; }
  printf '%s' "$answer" | jq -ce 'select(.errors | not) | .data' || { echo "$answer" >&2; return 1; }
}
# It only signs in with a link sent by mail: a mail server of one message, next to the app, reads it.
login() {
  touch "$work/mail"
  docker exec -i "$app" node - >"$work/mail" 2>/dev/null <<'JS' &
let text = "", data = false;
require("net").createServer((socket) => {
  socket.write("220 kept\r\n");
  socket.on("data", (chunk) => {
    text += chunk;
    if (data ? !text.includes("\r\n.\r\n") : !text.endsWith("\r\n")) return;
    if (data) {
      console.log("token " + text.replace(/=\r\n/g, "").match(/token(?:=3D|=|&#x3D;)([\w-]+)/)?.[1]);
      return socket.end("250 kept\r\n", () => process.exit());
    }
    data = /^DATA/i.test(text);
    text = "";
    socket.write(data ? "354 go on\r\n" : "250 kept\r\n");
  });
}).listen(2525, "127.0.0.1", () => console.log("ready"));
setTimeout(() => process.exit(1), 40000);
JS
  for _ in $(seq 20); do grep -q ready "$work/mail" && break; sleep 0.5; done
  device=$(api v1/auth/signin --data '{"email": "keeper@example.com"}' | jq -re .deviceIdentifier) || { echo "cannot ask for a link" >&2; exit 1; }
  for _ in $(seq 20); do grep -q token "$work/mail" && break; sleep 0.5; done
  token=$(sed -n 's/^token //p' "$work/mail")
  api v1/auth/verify --data "{\"deviceIdentifier\": \"$device\", \"token\": \"$token\"}" || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api v1/onboarding/config --data '{
    "VITE_ALLOWED_AUTH_PROVIDERS": "EMAIL", "MAILER_SMTP_ENABLE": "true", "MAILER_USE_CUSTOM_CONFIGS": "false",
    "MAILER_SMTP_URL": "smtp://127.0.0.1:2525", "MAILER_ADDRESS_FROM": "Kept <kept@example.com>"
  }' >/dev/null
  # It starts again with the new settings.
  for _ in $(seq 60); do
    api v1/auth/providers 2>/dev/null | grep -q EMAIL && break
    sleep 2
  done
  login
  id=$(gql 'mutation { createRESTRootUserCollection(title: "Kept collection") { id } }' | jq -re .createRESTRootUserCollection.id)
  gql 'mutation ($id: ID!, $request: String!) { createRESTUserRequest(collectionID: $id, title: "Kept request", request: $request) { id } }' \
    "{\"id\": \"$id\", \"request\": \"{\\\"v\\\": \\\"1\\\", \\\"name\\\": \\\"Kept request\\\", \\\"endpoint\\\": \\\"https://kept.example.com\\\"}\"}" >/dev/null
  gql 'mutation { createUserEnvironment(name: "Kept environment", variables: "[{\"key\": \"kept\", \"value\": \"Kept value\"}]") { id } }' >/dev/null
  ;;
verify)
  api v1/onboarding/status | jq -e .onboardingCompleted >/dev/null || { echo "the setup is gone" >&2; exit 1; }
  login
  id=$(gql '{ rootRESTUserCollections { id title } }' | jq -re '.rootRESTUserCollections[] | select(.title == "Kept collection") | .id') || { echo "the collection is gone" >&2; exit 1; }
  gql 'query ($id: ID!) { userRESTRequests(collectionID: $id) { title request } }' "{\"id\": \"$id\"}" |
    jq -e '.userRESTRequests[] | select(.title == "Kept request" and (.request | contains("https://kept.example.com")))' >/dev/null || { echo "the request is gone" >&2; exit 1; }
  gql '{ me { environments { name variables } } }' | jq -e '.me.environments[] | select(.name == "Kept environment" and (.variables | contains("Kept value")))' >/dev/null ||
    { echo "the environment is gone" >&2; exit 1; }
  ;;
esac
