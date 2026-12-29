#!/bin/sh
# An encrypted backup job, run once: its copy opens only with the stored passphrase. Through the app's own API.
set -eu
url=$2
container=$3-duplicati-1
password=$(docker exec "$container" printenv DUPLICATI__WEBSERVICE_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
token=$(jq -n --arg password "$password" '{Password: $password, RememberMe: false}' | api auth/login --data @- | jq -re .AccessToken) || { echo "cannot log in" >&2; exit 1; }
finish() {
  for _ in $(seq 40); do
    state=$(api "task/$1")
    case $(echo "$state" | jq -r .Status) in
    Completed) return ;;
    Failed) break ;;
    esac
    sleep 2
  done
  echo "the $2 did not finish: $state" >&2
  exit 1
}
case $1 in
seed)
  docker exec "$container" sh -c 'mkdir -p /data/kept-source && printf "Kept text" >/data/kept-source/kept.txt'
  job=$(api backups --data '{"Backup": {"Name": "Kept backup", "Description": "Kept text", "TargetURL": "file:///data/kept-target", "Sources": ["/data/kept-source/"], "Filters": [], "Metadata": {},
    "Settings": [{"Name": "encryption-module", "Value": "aes"}, {"Name": "passphrase", "Value": "kept-secret"}]}, "Schedule": null}' | jq -re .ID)
  finish "$(api "backup/$job/run" -X POST | jq -re .ID)" backup
  ;;
verify)
  job=$(api backups | jq -re '.[].Backup | select(.Name == "Kept backup" and .Description == "Kept text") | .ID') || { echo "the backup job is gone" >&2; exit 1; }
  time=$(api "backup/$job/filesets" | jq -re '.[0].Time') || { echo "the job lost its copy" >&2; exit 1; }
  docker exec "$container" rm -rf /data/kept-restored
  finish "$(api "backup/$job/restore" --data "{\"paths\": [\"/data/kept-source/kept.txt\"], \"time\": \"$time\", \"restore_path\": \"/data/kept-restored\", \"overwrite\": true, \"options\": {\"no-local-blocks\": \"true\"}}" | jq -re .ID)" restore
  [ "$(docker exec "$container" cat /data/kept-restored/kept.txt)" = "Kept text" ] || { echo "the copy does not restore" >&2; exit 1; }
  ;;
esac
