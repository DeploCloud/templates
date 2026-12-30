#!/bin/sh
# An account, a note that holds its recovery codes, and those codes, which the server encrypts, through the app's own API.
set -eu
web=$2
curl -fsS -m 30 "$web/" | grep -q "https://app.example.com" || { echo "the web app does not point at this server" >&2; exit 1; }
# Only the web app has a published port in the test; in an install both are on the same domain.
url=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$3-standard-notes-1" | cut -d ' ' -f 1):3000
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Content-Type: application/json" ${token:+-H "Authorization: Bearer $token"} "$url/$path" "$@"
}
verifier=$(openssl rand -hex 32)
challenge=$(printf %s "$(printf %s "$verifier" | sha256sum | cut -d ' ' -f 1)" | base64 -w 0 | tr '+/' '-_' | tr -d =)
recover() { api v1/recovery/login-params --data "{\"api_version\": \"20200115\", \"username\": \"keeper@example.com\", \"code_challenge\": \"$challenge\", \"recovery_codes\": \"$1\"}" 2>/dev/null; }
# The web app answers long before the server has prepared its database.
for _ in $(seq 60); do
  status=$(curl -s -m 10 -o /dev/null -w '%{http_code}' -H "Content-Type: application/json" "$url/v2/login-params" --data '{"api": "20200115", "email": "nobody@example.com", "code_challenge": "kept"}') || true
  case $status in 000 | 5*) sleep 2 ;; *) break ;; esac
done
if [ "$1" = seed ]; then
  api v1/users --data '{"api": "20200115", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "ephemeral": false, "version": "004", "pw_nonce": "kept", "identifier": "keeper@example.com", "origination": "registration", "created": "1767312000000"}' >/dev/null
fi
api v2/login-params --data "{\"api\": \"20200115\", \"email\": \"keeper@example.com\", \"code_challenge\": \"$challenge\"}" >/dev/null
answer=$(api v2/login --data "{\"api\": \"20200115\", \"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026\", \"code_verifier\": \"$verifier\", \"ephemeral\": false}") || answer=
token=$(printf %s "$answer" | jq -re '(.data // .).session.access_token') || { echo "cannot log in: $answer" >&2; exit 1; }
case $1 in
seed)
  codes=$(api v1/recovery/codes -X POST -H "x-server-password: Kept-by-Deplo-2026" | jq -re '(.data // .).recoveryCodes')
  api v1/items --data "{\"api\": \"20200115\", \"items\": [{\"uuid\": \"7b0c1f3e-5d0a-4c1e-9a57-2f1f6f0a2026\", \"content_type\": \"Note\", \"content\": \"Kept text $codes\", \"enc_item_key\": \"kept\"}]}" |
    jq -e '(.data // .).saved_items | length == 1' >/dev/null || { echo "the note was not saved" >&2; exit 1; }
  ;;
verify)
  codes=$(api v1/items --data '{"api": "20200115", "items": [], "limit": 100}' | jq -re '(.data // .).retrieved_items[] | select(.content_type == "Note") | .content | ltrimstr("Kept text ")') || { echo "the note is gone" >&2; exit 1; }
  token=
  recover "$codes" >/dev/null || { echo "the recovery codes are gone" >&2; exit 1; }
  ! recover "wrong codes" >/dev/null || { echo "any recovery code is accepted" >&2; exit 1; }
  ;;
esac
