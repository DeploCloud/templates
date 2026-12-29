#!/bin/sh
# A secret and the user who may read it, through the app's own API. The unseal key its first page gives is noted in the
# app's own volume: every start asks for it.
set -eu
url=$2
vault=$3-vault-1
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Vault-Token: ${token:-}" "$url/v1/$path" "$@"
}
# Unsealed, it needs a moment to lead its own cluster.
ready() {
  for _ in $(seq 60); do
    api sys/health >/dev/null 2>&1 && return
    sleep 1
  done
  echo "it does not open: $(curl -sS -m 30 "$url/v1/sys/health")" >&2
  exit 1
}
case $1 in
seed)
  keys=$(api sys/init -X PUT --data '{"secret_shares": 1, "secret_threshold": 1}')
  key=$(echo "$keys" | jq -re '.keys_base64[0]')
  echo "$key" | docker exec -i "$vault" sh -c 'cat >/vault/logs/kept.key'
  api sys/unseal -X PUT --data "{\"key\": \"$key\"}" >/dev/null
  ready
  token=$(echo "$keys" | jq -re .root_token)
  api sys/mounts/kept --data '{"type": "kv", "options": {"version": "2"}}'
  api sys/policies/acl/kept -X PUT --data '{"policy": "path \"kept/*\" { capabilities = [\"create\", \"update\", \"read\"] }"}'
  api sys/auth/userpass --data '{"type": "userpass"}'
  api auth/userpass/users/keeper --data '{"password": "Kept-by-Deplo-2026", "token_policies": "kept"}'
  for _ in $(seq 30); do
    api kept/data/kept --data '{"data": {"password": "kept-secret"}}' >/dev/null 2>&1 && break
    sleep 1
  done
  ;;
verify)
  key=$(docker exec "$vault" cat /vault/logs/kept.key) || { echo "it was never set up" >&2; exit 1; }
  api sys/unseal -X PUT --data "{\"key\": \"$key\"}" | jq -e '.sealed == false' >/dev/null || { echo "its key does not open it any more" >&2; exit 1; }
  ready
  token=$(api auth/userpass/login/keeper --data '{"password": "Kept-by-Deplo-2026"}' | jq -re .auth.client_token) || { echo "cannot log in" >&2; exit 1; }
  api kept/data/kept | jq -e '.data.data.password == "kept-secret"' >/dev/null || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
