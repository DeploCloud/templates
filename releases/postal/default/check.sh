#!/bin/sh
# An organization with a mail server, its API key and signing key for a domain, and a message with a file. The server
# is in development mode, where the app keeps each message and sends none.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
: >"$work/jar"
# Kept by hand: curl drops cookies marked secure over plain http.
web() {
  path=$1
  shift
  code=0
  curl --fail-with-body -sS -m 60 -D "$work/head" -H "Cookie: $(tr '\n' ';' <"$work/jar")" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Origin: https://app.example.com" "$url/$path" "$@" || code=$?
  sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p' "$work/head" | tr -d '\r' | cat "$work/jar" - | awk -F= '{ all[$1] = $0 } END { for (name in all) print all[name] }' >"$work/new"
  mv "$work/new" "$work/jar"
  return $code
}
csrf() { csrf=$(web "$1" | grep -o '<meta name="csrf-token" content="[^"]*"' | sed 's/.*content="//; s/"$//'); }
create() {
  path=$1
  shift
  web "$path" -H "Accept: application/json" -H "X-CSRF-Token: $csrf" "$@" | jq -e .redirect_to >/dev/null
}
api() {
  path=$1
  shift
  web "api/v1/$path" -H "X-Server-API-Key: $key" -H "Content-Type: application/json" "$@"
}
# The key as the app shows it.
key() { key=$(web org/kept/servers/mail/credentials | sed -n 's/.*credentialList__key[^>]*>\([A-Za-z0-9]*\)<.*/\1/p' | head -n 1); }
csrf login
web login -o /dev/null --data-urlencode "authenticity_token=$csrf" --data-urlencode "email_address=$(docker exec "$3-postal-1" printenv ADMIN_EMAIL)" \
  --data-urlencode "password=$(docker exec "$3-postal-1" printenv ADMIN_PASSWORD)"
csrf ""
web settings -o /dev/null -w '%{http_code}' | grep -q 200 || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  create organizations -d "organization[name]=Kept organization" -d "organization[permalink]=kept"
  create org/kept/servers -d "server[name]=Kept server" -d "server[permalink]=mail" -d "server[mode]=Development"
  create org/kept/servers/mail/domains -d "domain[name]=kept.example.com"
  create org/kept/servers/mail/credentials -d "credential[type]=API" -d "credential[name]=Kept key" -d "credential[hold]=0"
  key
  api send/message --data "{\"to\": [\"reader@example.com\"], \"from\": \"keeper@kept.example.com\", \"subject\": \"Kept subject\", \"plain_body\": \"Kept text\",
    \"attachments\": [{\"name\": \"kept.txt\", \"content_type\": \"text/plain\", \"data\": \"$(printf 'Kept file' | base64)\"}]}" >"$work/sent"
  jq -e '.status == "success"' "$work/sent" >/dev/null || { cat "$work/sent" >&2; exit 1; }
  ;;
verify)
  web org/kept/servers/mail >/dev/null || { echo "the mail server is gone" >&2; exit 1; }
  key
  [ -n "$key" ] || { echo "the API key is gone" >&2; exit 1; }
  for _ in $(seq 30); do
    api messages/message --data '{"id": 1, "_expansions": true}' >"$work/message"
    ! jq -e '.data.status.status == "Held"' "$work/message" >/dev/null || break
    sleep 2
  done
  jq -e '.data | .status.status == "Held" and .details.subject == "Kept subject" and (.plain_body | contains("Kept text"))' "$work/message" >/dev/null || { echo "the message is gone" >&2; exit 1; }
  [ "$(jq -r '.data.attachments[0].data' "$work/message" | base64 -d)" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
