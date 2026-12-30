#!/bin/sh
# A workflow that uses a saved secret, its run with the log, and a wiki page, through the app's own API.
set -eu
password=$(docker exec "$3-dagu-1" printenv ADMIN_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
# The secret's value is hidden in every log, so the workflow prints its sum.
sum=$(printf Kept-secret-2026 | sha256sum | cut -d ' ' -f 1)
run() {
  api dags/kept/start --data "{\"dagRunId\": \"$1\"}" >/dev/null
  for _ in $(seq 60); do
    status=$(api "dag-runs/kept/$1" | jq -r .dagRunDetails.statusLabel) || status=
    case $status in succeeded) return ;; failed | aborted | rejected) break ;; esac
    sleep 1
  done
  echo "the workflow does not succeed: $status" >&2
  exit 1
}
log() { api "dag-runs/kept/$1/steps/kept-step/log" | jq -r '.content // .stdoutContent // ""' | grep -q "$sum"; }
token=$(api auth/login --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api secrets --data '{"ref": "kept-secret", "providerType": "dagu-managed", "value": "Kept-secret-2026"}' >/dev/null
  spec='name: kept
description: Kept workflow
secrets:
  - name: KEPT
    ref: kept-secret
steps:
  - name: kept-step
    command: printf "%s" "$KEPT" | sha256sum'
  api dags --data "$(jq -n --arg spec "$spec" '{name: "kept", spec: $spec}')" >/dev/null
  api wiki --data '{"id": "kept/page", "content": "Kept text"}' >/dev/null
  run kept-run-1
  log kept-run-1 || { echo "the run has no log: $(api dag-runs/kept/kept-run-1/steps/kept-step/log)" >&2; exit 1; }
  ;;
verify)
  api dags/kept/spec | jq -e '.spec | contains("Kept workflow")' >/dev/null || { echo "the workflow is gone" >&2; exit 1; }
  api "wiki/page?path=kept%2Fpage" | jq -e '.content | contains("Kept text")' >/dev/null || { echo "the wiki page is gone" >&2; exit 1; }
  log kept-run-1 || { echo "the old run, or its log, is gone" >&2; exit 1; }
  again=kept-$(date +%s)
  run "$again"
  log "$again" || { echo "the secret has another value" >&2; exit 1; }
  ;;
esac
