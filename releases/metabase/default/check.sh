#!/bin/sh
# An account, a database connection with its password and a question that runs on it, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Metabase-Session: ${session:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
case $1 in
seed)
  setup=$(api session/properties | jq -re '."setup-token"')
  session=$(api setup --data "{\"token\": \"$setup\", \"prefs\": {\"site_name\": \"Kept site\"},
    \"user\": {\"first_name\": \"Keeper\", \"last_name\": \"Kept\", \"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026\"}}" | jq -re .id)
  password=$(docker exec "$3-metabase-1" printenv MB_DB_PASS)
  database=$(api database --data "{\"name\": \"Kept database\", \"engine\": \"postgres\",
    \"details\": {\"host\": \"metabase-db\", \"port\": 5432, \"dbname\": \"postgres\", \"user\": \"metabase\", \"password\": \"$password\"}}" | jq -re .id)
  api card --data "{\"name\": \"Kept question\", \"display\": \"table\", \"visualization_settings\": {},
    \"dataset_query\": {\"type\": \"native\", \"database\": $database, \"native\": {\"query\": \"SELECT 'Kept answer' AS answer\"}}}" >/dev/null
  ;;
verify)
  session=$(api session --data '{"username": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .id) || { echo "cannot log in" >&2; exit 1; }
  id=$(api card | jq -re '.[] | select(.name == "Kept question") | .id') || { echo "the question is gone" >&2; exit 1; }
  api "card/$id/query" -X POST | jq -e '.data.rows[0][0] == "Kept answer"' >/dev/null || { echo "the question does not run on its database" >&2; exit 1; }
  ;;
esac
