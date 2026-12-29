#!/bin/sh
# It keeps nothing: it answers whoever has the generated key, and nobody else.
set -eu
url=$2
key=$(docker exec "$3-cobalt-1" printenv ACCESS_KEY)
ask() {
  curl -sS -m 30 -H "Accept: application/json" -H "Content-Type: application/json" "$url/" --data '{"url": "https://kept.example.com/video"}' "$@" | jq -r .error.code
}
curl -fsS -m 30 "$url/" | jq -e '.cobalt.services | length > 0' >/dev/null || { echo "it does not describe itself" >&2; exit 1; }
answer=$(ask)
[ "$answer" = error.api.auth.key.missing ] || { echo "it works without a key: $answer" >&2; exit 1; }
answer=$(ask -H "Authorization: Api-Key $key")
[ "$answer" = error.api.link.invalid ] || { echo "it refuses the generated key: $answer" >&2; exit 1; }
