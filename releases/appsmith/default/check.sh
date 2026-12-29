#!/bin/sh
# An account with its photo, an app and a connection to the built-in database with its password, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
photo=$(mktemp)
trap 'rm -f "$jar" "$photo"' EXIT
# One pixel, as an icon: any other image is scaled and saved again.
echo AAABAAEAAQEAAAEAIABGAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAABAAAAAQgGAAAAHxXEiQAAAA1JREFUeNpj/P+foR4AB4ICfz3ISO8AAAAASUVORK5CYII= | base64 -d >"$photo"
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Requested-By: Appsmith" -H "Origin: https://app.example.com" "$url/api/v1/$path" "$@"
}
json="Content-Type: application/json"
# A page answers while the server behind it is still starting.
for _ in $(seq 60); do
  api users/me >/dev/null 2>&1 && break
  sleep 2
done
login() {
  api login -o /dev/null --data-urlencode username=keeper@example.com -d password=Kept-by-Deplo-2026
  api users/me | jq -e '.data.email == "keeper@example.com"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api users/super -o /dev/null -d name=Keeper --data-urlencode email=keeper@example.com -d password=Kept-by-Deplo-2026 -d allowCollectingAnonymousData=false -d signupForNewsletter=false
  login
  api users/photo -F "file=@$photo;type=image/x-icon;filename=kept.ico" >/dev/null
  space=$(api workspaces -H "$json" --data '{"name": "Kept workspace"}' | jq -re .data.id)
  api applications -H "$json" --data "{\"workspaceId\": \"$space\", \"name\": \"Kept app\"}" >/dev/null
  docker exec -i -u postgres "$3-appsmith-1" psql -q -v ON_ERROR_STOP=1 appsmith >&2 <<'SQL'
CREATE ROLE appsmith LOGIN PASSWORD 'Kept-by-Deplo-2026';
CREATE TABLE kept (note text);
ALTER TABLE kept OWNER TO appsmith;
SQL
  plugin=$(api "plugins?workspaceId=$space" | jq -re '.data[] | select(.packageName == "postgres-plugin") | .id')
  api datasources -H "$json" --data "{\"name\": \"Kept database\", \"pluginId\": \"$plugin\", \"workspaceId\": \"$space\", \"datasourceStorages\": {\"unused_env\": {
    \"environmentId\": \"unused_env\", \"isConfigured\": true, \"datasourceConfiguration\": {
      \"endpoints\": [{\"host\": \"127.0.0.1\", \"port\": 5432}],
      \"connection\": {\"mode\": \"READ_WRITE\", \"ssl\": {\"authType\": \"DEFAULT\"}},
      \"authentication\": {\"authenticationType\": \"dbAuth\", \"username\": \"appsmith\", \"password\": \"Kept-by-Deplo-2026\", \"databaseName\": \"appsmith\"}
    }
  }}}" >/dev/null
  ;;
verify)
  login
  api users/photo | cmp -s - "$photo" || { echo "the photo is gone" >&2; exit 1; }
  space=$(api workspaces/home | jq -re '.data[] | select(.name == "Kept workspace") | .id') || { echo "the workspace is gone" >&2; exit 1; }
  api "applications/home?workspaceId=$space" | jq -e 'any(.data[]; .name == "Kept app")' >/dev/null || { echo "the app is gone" >&2; exit 1; }
  source=$(api "datasources?workspaceId=$space" | jq -re '.data[] | select(.name == "Kept database") | .id') || { echo "the database connection is gone" >&2; exit 1; }
  # The API never shows the password, so the app has to connect with it.
  tables=$(api "datasources/$source/structure?ignoreCache=true")
  printf %s "$tables" | jq -e 'any(.data.tables[]?; .name | endswith("kept"))' >/dev/null || { echo "the database connection does not work: $tables" >&2; exit 1; }
  ;;
esac
