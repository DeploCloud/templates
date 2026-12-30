#!/bin/sh
# A connection with its password and a saved query, through the app's own API. The app then uses that password on a server that only writes down what it hears.
set -eu
url=$2
container=$3-dbgate-1
heard=$(mktemp)
trap 'rm -f "$heard"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/$path" "$@"
}
login=$(docker exec "$container" printenv LOGIN)
password=$(docker exec "$container" printenv PASSWORD)
provider=$(api auth/get-providers --data '{}' | jq -re .default)
token=$(api auth/login --data "{\"amoid\": \"$provider\", \"login\": \"$login\", \"password\": \"$password\"}" | jq -re .accessToken) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api connections/save --data '{"displayName": "Kept connection", "engine": "redis@dbgate-plugin-redis", "server": "127.0.0.1", "port": "6390", "password": "Kept-by-Deplo-2026", "passwordMode": "saveEncrypted"}' >/dev/null
  api files/save --data '{"folder": "sql", "file": "Kept query", "data": "select '"'kept'"'", "format": "text"}' >/dev/null
  ;;
verify)
  [ "$(api files/load --data '{"folder": "sql", "file": "Kept query", "format": "text"}' | jq -r .)" = "select 'kept'" ] || { echo "the saved query is gone" >&2; exit 1; }
  id=$(api connections/list --data '{}' | jq -re '.[] | select(.displayName == "Kept connection") | ._id') || { echo "the connection is gone" >&2; exit 1; }
  docker exec "$container" node -e '
    const server = require("net").createServer((client) => client.on("error", () => {}).on("data", (data) => {
      process.stdout.write(data);
      client.end("-ERR no\r\n");
      setTimeout(() => process.exit(), 500);
    }));
    server.listen(6390, "127.0.0.1");
    setTimeout(() => process.exit(), 30000);' >"$heard" &
  sleep 2
  api server-connections/refresh --data "{\"conid\": \"$id\"}" >/dev/null
  wait $!
  grep -q Kept-by-Deplo-2026 "$heard" || { echo "the connection lost its password: $(cat "$heard")" >&2; exit 1; }
  ;;
esac
