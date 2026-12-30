#!/bin/sh
# The first account with its picture and a project whose stored database password runs a saved query, its rows kept in the file store.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 90 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H 'Content-Type: application/json' "$url/api/$path" "$@" || { echo "$path is refused" >&2; return 1; }
}
for _ in $(seq 60); do
  api v1/health -o /dev/null 2>/dev/null && break
  sleep 2
done
# run <project> <sql>: the rows of a query, once it is done.
run() {
  query=$(api "v2/projects/$1/query/sql" -d "$(jq -cn --arg sql "$2" '{sql: $sql, limit: 10}')" | jq -re .results.queryUuid)
  for _ in $(seq 30); do
    answer=$(api "v2/projects/$1/query/$query")
    case $(echo "$answer" | jq -r .results.status) in
    ready) echo "$answer" && return 0 ;;
    pending | queued | executing) sleep 2 ;;
    *) break ;;
    esac
  done
  echo "the query does not finish: $answer" >&2
  return 1
}
case $1 in
seed)
  api v1/user -o /dev/null -d '{"firstName": "Kept", "lastName": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
  api v1/org -o /dev/null -X PUT -d '{"name": "Kept company"}'
  base64 -d >"$work/picture.png" <<'PNG'
iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
PNG
  curl -fsS -m 60 -o /dev/null -X PUT -b "$work/jar" -H "X-Forwarded-Proto: https" -H 'Content-Type: image/png' --data-binary @"$work/picture.png" "$url/api/v1/user/me/avatar"
  password=$(docker exec "$3-lightdash-db-1" printenv POSTGRES_PASSWORD)
  project=$(api v1/org/projects -d "{\"name\": \"Kept project\", \"type\": \"DEFAULT\", \"dbtVersion\": \"v1.9\", \"dbtConnection\": {\"type\": \"none\"},
    \"warehouseConnection\": {\"type\": \"postgres\", \"host\": \"lightdash-db\", \"port\": 5432, \"user\": \"lightdash\", \"password\": \"$password\", \"dbname\": \"lightdash\", \"schema\": \"public\", \"sslmode\": \"disable\"}}" | jq -re .results.project.projectUuid)
  space=$(api "v1/projects/$project/spaces" -d '{"name": "Kept space"}' | jq -re .results.uuid)
  api "v1/projects/$project/sqlRunner/saved" -o /dev/null -d "{\"name\": \"Kept chart\", \"description\": null, \"sql\": \"select 'Kept ' || (40 + 2) as answer\", \"limit\": 10, \"spaceUuid\": \"$space\",
    \"config\": {\"type\": \"table\", \"metadata\": {\"version\": 1}, \"columns\": {}}}"
  run "$project" "select 1 as one" >/dev/null
  ;;
verify)
  user=$(api v1/login -d '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}') || { echo "cannot sign in" >&2; exit 1; }
  picture=$(api v1/user | jq -re .results.avatarUrl) || { echo "the picture is gone: $user" >&2; exit 1; }
  api "${picture#*/api/}" -o "$work/picture" && [ -s "$work/picture" ] || { echo "the picture does not open" >&2; exit 1; }
  project=$(api v1/org/projects | jq -re '.results[] | select(.name == "Kept project") | .projectUuid') || { echo "the project is gone" >&2; exit 1; }
  sql=$(api "v1/projects/$project/sqlRunner/saved/slug/kept-chart" | jq -re .results.sql) || { echo "the chart is gone" >&2; exit 1; }
  run "$project" "$sql" | grep -q 'Kept 42' || { echo "the chart does not run" >&2; exit 1; }
  ;;
esac
