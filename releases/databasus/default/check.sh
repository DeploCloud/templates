#!/bin/sh
# The administrator, a database and an encrypted backup of it, through the app's own API. That database runs in the
# app's container only while the backup is made. Reading the backup again needs its key, its file and its record.
set -eu
url=$2
app=$3-databasus-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
touch "$work/jar"
bin=/usr/lib/postgresql/17/bin
account='"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"'
login() { api sessions --data "{$account}" | jq -e '.outcome == "COMPLETED"' >/dev/null || { echo "cannot log in" >&2; exit 1; }; }
case $1 in
seed)
  api users --data "{$account, \"name\": \"Keeper\"}" >/dev/null
  login
  space=$(api workspaces --data '{"name": "Kept workspace"}' | jq -re .id)
  storage=$(api storages --data "{\"workspaceId\": \"$space\", \"name\": \"Kept storage\", \"settings\": {\"type\": \"LOCAL\"}}" | jq -re .id)
  docker exec -u databasus "$app" sh -ec "
    printf Kept-by-Deplo-2026 >/tmp/kept.password
    $bin/initdb -D /tmp/kept -U keeper -A scram-sha-256 --pwfile=/tmp/kept.password >/dev/null
    $bin/pg_ctl -D /tmp/kept -w -l /tmp/kept.log -o '-p 5999 -k /tmp -c listen_addresses=127.0.0.1' start >/dev/null
    export PGPASSWORD=Kept-by-Deplo-2026
    $bin/psql -q -h 127.0.0.1 -p 5999 -U keeper -d postgres -c 'CREATE TABLE kept AS SELECT 1 AS id, md5(1::text) AS text'"
  database=$(api databases --data "{\"workspaceId\": \"$space\", \"name\": \"Kept database\", \"notifierIds\": [], \"settings\": {
    \"type\": \"POSTGRES_LOGICAL\", \"host\": \"127.0.0.1\", \"port\": 5999, \"username\": \"keeper\", \"password\": \"Kept-by-Deplo-2026\", \"database\": \"postgres\",
    \"sslMode\": \"disable\", \"sshTunnel\": {\"isEnabled\": false}, \"includeSchemas\": [], \"excludeTables\": [], \"excludeTableData\": [], \"cpuCount\": 1, \"isSkipUserMappings\": false}}" | jq -re .id)
  api "backup-configs/$database" -X PUT --data "{\"isBackupsEnabled\": true, \"storages\": [{\"storageId\": \"$storage\"}], \"encryption\": \"ENCRYPTED\", \"settings\": {
    \"type\": \"LOGICAL\", \"schedule\": {\"type\": \"MONTHLY\", \"dayOfMonth\": 1, \"timeOfDay\": \"04:00\"}, \"isRetryIfFailed\": false, \"maxFailedTriesCount\": 1, \"notificationTriggers\": [],
    \"retention\": {\"policy\": \"COUNT\", \"period\": \"YEAR\", \"count\": 10, \"gfsHours\": 0, \"gfsDays\": 0, \"gfsWeeks\": 0, \"gfsMonths\": 0, \"gfsYears\": 0}}}" >/dev/null
  api logical-backups --data "{\"databaseId\": \"$database\"}" >/dev/null
  for _ in $(seq 60); do
    backup=$(api "logical-backups?databaseId=$database" | jq -c '.items[0]')
    case $backup in *IN_PROGRESS*) sleep 2 ;; *) break ;; esac
  done
  docker exec -u databasus "$app" sh -c "$bin/pg_ctl -D /tmp/kept -m fast stop >/dev/null; rm -rf /tmp/kept /tmp/kept.*"
  echo "$backup" | jq -e '.status == "COMPLETED" and .encryption == "ENCRYPTED"' >/dev/null || { echo "no backup: $backup" >&2; exit 1; }
  ;;
verify)
  login
  space=$(api workspaces | jq -re '.items[] | select(.name == "Kept workspace") | .id') || { echo "the workspace is gone" >&2; exit 1; }
  database=$(api "databases?workspaceId=$space" | jq -re '.items[] | select(.name == "Kept database") | .id') || { echo "the database is gone" >&2; exit 1; }
  backup=$(api "logical-backups?databaseId=$database" | jq -re '.items[] | select(.status == "COMPLETED") | .id' | tail -n 1)
  [ -n "$backup" ] || { echo "the backup is gone" >&2; exit 1; }
  token=$(api download-tokens --data "{\"backupId\": \"$backup\"}" | jq -re .token)
  api "logical-backups/$backup/file?token=$token" >"$work/kept.dump"
  docker exec -i -u databasus "$app" $bin/pg_restore -f - <"$work/kept.dump" | grep -q c4ca4238a0b923820dcc509a6f75849b || { echo "the backup cannot be read" >&2; exit 1; }
  ;;
esac
