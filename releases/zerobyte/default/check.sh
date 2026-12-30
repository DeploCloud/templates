#!/bin/sh
# The first account and a backup it made of a file into an encrypted repository, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Origin: https://app.example.com" -H "X-Forwarded-Proto: https" -H "X-Forwarded-Host: app.example.com" "$url/api/$path" "$@"
}
case $1 in
seed)
  api auth/sign-up/email --json '{"email": "keeper@example.com", "username": "keeper", "name": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  docker exec "$3-zerobyte-1" sh -c 'mkdir -p /var/lib/zerobyte/kept && printf "Kept file" >/var/lib/zerobyte/kept/kept.txt'
  volume=$(api v1/volumes --json '{"sourceKind": "managed", "name": "Kept volume", "config": {"backend": "directory", "path": "/var/lib/zerobyte/kept"}}' | jq -re .shortId)
  repository=$(api v1/repositories --json '{"name": "Kept repository", "config": {"backend": "local", "path": "/var/lib/zerobyte/repositories/kept"}}' | jq -re '.repository | .shortId // .id')
  schedule=$(api v1/backups --json "{\"name\": \"Kept backup\", \"volumeId\": \"$volume\", \"repositoryId\": \"$repository\", \"enabled\": true, \"cronExpression\": \"0 3 1 1 *\"}" | jq -re .shortId)
  api "v1/backups/$schedule/run" -X POST >/dev/null
  for _ in $(seq 60); do
    [ "$(api "v1/backups/$schedule" | jq -r .lastBackupStatus)" != success ] || exit 0
    sleep 2
  done
  echo "the backup did not finish: $(api "v1/backups/$schedule")" >&2
  exit 1
  ;;
verify)
  api auth/sign-in/username --json '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  api v1/backups | jq -e 'any(.[]; .name == "Kept backup" and .enabled and .cronExpression == "0 3 1 1 *")' >/dev/null || { echo "the schedule is gone" >&2; exit 1; }
  repository=$(api v1/repositories | jq -re '.[] | select(.name == "Kept repository") | .shortId') || { echo "the repository is gone" >&2; exit 1; }
  snapshot=$(api "v1/repositories/$repository/snapshots" | jq -re '.[0] | .short_id // .shortId // .id') || { echo "the backup is gone" >&2; exit 1; }
  file=$(api "v1/repositories/$repository/snapshots/$snapshot/dump?path=/var/lib/zerobyte/kept/kept.txt&kind=file" | tr -d '\0') || { echo "the backup does not open" >&2; exit 1; }
  [ "$file" = "Kept file" ] || { echo "the file is gone from the backup: $file" >&2; exit 1; }
  ;;
esac
