#!/bin/sh
# A script and a connection with its password. To prove the password, the check waits for it as the database.
set -eu
url=$2
password=$(docker exec "$3-cloudbeaver-1" printenv CB_ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar" "$jar.sent" "$jar.error"' EXIT
api() {
  answer=$(jq -n --arg query "$1" --argjson variables "${2:-null}" '{$query, $variables}' | curl -fsS -m 90 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/gql" --data @-)
  echo "$answer" | jq -e 'select(.errors == null) | .data' || { echo "$answer" | cut -c1-600 >&2; return 1; }
}
api 'mutation { openSession { valid } }' >/dev/null
sign_in() {
  api 'query($credentials: Object) { authLogin(provider: "local", credentials: $credentials) { userTokens { userId } } }' \
    "{\"credentials\": {\"user\": \"cbadmin\", \"password\": \"$(printf %s "$password" | md5sum | cut -c1-32 | tr a-f A-F)\"}}" >/dev/null
}
# The app refuses two sign-ins within a second.
sign_in 2>/dev/null || { sleep 3; sign_in; } || { echo "cannot log in" >&2; exit 1; }
projects=$(api '{ listProjects { id canEditDataSources canEditResources } }')
project=$(echo "$projects" | jq -re 'first(.listProjects[] | select(.canEditDataSources and .canEditResources)) | .id') || { echo "no project to work in: $projects" >&2; exit 1; }
in="{\"project\": \"$project\"}"
case $1 in
seed)
  api 'mutation($config: ConnectionConfig!, $project: ID) { createConnection(config: $config, projectId: $project) { id } }' '{"config": {"name": "Kept database", "driverId": "postgresql:postgres-jdbc", "configurationType": "MANUAL", "hidden": false,
    "host": "127.0.0.1", "port": "5433", "databaseName": "kept", "authModelId": "native", "saveCredentials": true, "credentials": {"userName": "keeper", "userPassword": "Kept-by-Deplo-2026"}}, "project": "'"$project"'"}' >/dev/null
  api 'mutation($project: String!) { rmWriteResourceStringContent(projectId: $project, resourcePath: "kept.sql", data: "SELECT 2026;", forceOverwrite: true) }' "$in" >/dev/null
  ;;
verify)
  id=$(api 'query($project: ID) { userConnections(projectId: $project) { id name } }' "$in" | jq -re '.userConnections[] | select(.name == "Kept database") | .id') || { echo "the connection is gone" >&2; exit 1; }
  api 'query($project: String!) { rmReadResourceAsString(projectId: $project, resourcePath: "kept.sql") }' "$in" | jq -e '.rmReadResourceAsString == "SELECT 2026;"' >/dev/null || { echo "the script is gone" >&2; exit 1; }
  docker exec -i "$3-cloudbeaver-1" perl - >"$jar.sent" <<'PERL' &
use IO::Socket::INET;
my $server = IO::Socket::INET->new(Listen => 5, LocalAddr => "127.0.0.1", LocalPort => 5433, ReuseAddr => 1) or die "cannot listen: $!";
alarm 60;
while (my $client = $server->accept) {
  while (read($client, my $size, 4) == 4) {
    read $client, my $message, unpack("N", $size) - 4;
    if (unpack("N", $message) >= 80877100) { syswrite $client, "N"; next }
    syswrite $client, pack("aNN", "R", 8, 3);
    read $client, my $head, 5;
    read $client, my $secret, unpack("xN", $head) - 5;
    print $secret;
    exit;
  }
}
PERL
  sleep 3
  api 'mutation($id: ID!, $project: ID) { initConnection(id: $id, projectId: $project) { connected } }' "{\"id\": \"$id\", \"project\": \"$project\"}" >/dev/null 2>"$jar.error" || true
  wait $! || true
  [ "$(cat "$jar.sent")" = Kept-by-Deplo-2026 ] || { echo "its password is gone: $(cat "$jar.sent" "$jar.error")" >&2; exit 1; }
  ;;
esac
