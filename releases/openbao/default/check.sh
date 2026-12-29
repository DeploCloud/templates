#!/bin/sh
# A secret, a user who may read it and a text encrypted with a key only the app has, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-openbao-1" printenv BAO_ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Vault-Token: ${token:-}" "$url/v1/$path" "$@"
}
login() { token=$(api "auth/userpass/login/$1" --data "{\"password\": \"$2\"}" | jq -re .auth.client_token); }
# Unsealed, it needs a moment to lead its own cluster.
for _ in $(seq 60); do
  login admin "$password" 2>/dev/null && break
  sleep 1
done
login admin "$password" || { echo "cannot log in: $(curl -sS -m 30 "$url/v1/sys/health")" >&2; exit 1; }
case $1 in
seed)
  api sys/policies/acl/kept -X PUT --data '{"policy": "path \"secret/data/kept\" { capabilities = [\"read\"] }\npath \"transit/decrypt/kept\" { capabilities = [\"update\"] }"}'
  api auth/userpass/users/keeper --data '{"password": "Kept-by-Deplo-2026", "token_policies": "kept"}'
  api sys/mounts/transit --data '{"type": "transit"}'
  api transit/keys/kept -X POST >/dev/null
  text=$(api transit/encrypt/kept --data "{\"plaintext\": \"$(printf 'Kept text' | base64)\"}" | jq -re .data.ciphertext)
  api secret/data/kept --data "{\"data\": {\"password\": \"kept-secret\", \"text\": \"$text\"}}" >/dev/null
  ;;
verify)
  login keeper Kept-by-Deplo-2026 || { echo "the user is gone" >&2; exit 1; }
  secret=$(api secret/data/kept | jq -ce '.data.data | select(.password == "kept-secret")') || { echo "the secret is gone" >&2; exit 1; }
  [ "$(api transit/decrypt/kept --data "{\"ciphertext\": \"$(echo "$secret" | jq -r .text)\"}" | jq -re .data.plaintext | base64 -d)" = "Kept text" ] ||
    { echo "the key is gone" >&2; exit 1; }
  ;;
esac
