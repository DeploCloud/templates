#!/bin/sh
# An account, a project with a script, and a database server it manages, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 ${token:+-H "Authorization: Bearer $token"} -H "Content-Type: application/json" "$url/v1/$path" "$@"
}
script="SELECT 'Kept text';"
case $1 in
seed)
  api auth/signup --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "title": "Keeper"}' >/dev/null
  ;;
esac
token=$(api auth/login --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api "projects?projectId=kept-project" --data '{"title": "Kept project"}' >/dev/null
  api projects/kept-project/sheets --data "{\"content\": \"$(printf %s "$script" | base64 -w 0)\"}" >/dev/null
  api "instances?instanceId=kept-server" --data '{"title": "Kept server", "engine": "POSTGRES", "environment": "environments/prod", "activation": false, "dataSources": [
    {"id": "admin", "type": "ADMIN", "host": "172.17.0.1", "port": "15432", "username": "keeper", "password": "Kept-by-Deplo-2026"}
  ]}' >/dev/null
  ;;
verify)
  api projects/kept-project | jq -e '.title == "Kept project"' >/dev/null || { echo "the project is gone" >&2; exit 1; }
  # A script goes by the hash of its text.
  found=$(api "projects/kept-project/sheets/$(printf %s "$script" | sha256sum | cut -d ' ' -f 1)?raw=true" | jq -re .content | base64 -d) || { echo "the script is gone" >&2; exit 1; }
  [ "$found" = "$script" ] || { echo "the script lost its text: $found" >&2; exit 1; }
  api instances/kept-server | jq -e '.title == "Kept server" and .dataSources[0].host == "172.17.0.1" and .dataSources[0].username == "keeper"' >/dev/null || { echo "the database server is gone" >&2; exit 1; }
  # The password is never shown, so this script is the database server and reads what the app signs in with.
  password=$(python3 - "$url/v1/instances/kept-server:sync" "$token" <<'PY'
import socket, struct, sys, threading, urllib.request
server = socket.create_server(("172.17.0.1", 15432))
server.settimeout(60)
headers = {"Authorization": f"Bearer {sys.argv[2]}", "Content-Type": "application/json"}
sync = urllib.request.Request(sys.argv[1], b"{}", headers)
threading.Thread(target=urllib.request.urlopen, args=(sync,), daemon=True).start()
version = 0
while version != 3:
    # The app asks for TLS first, and may dial again when it is refused.
    app = server.accept()[0]
    app.settimeout(60)
    stream = app.makefile("rwb")
    while version != 3 and (start := stream.read(8)):
        size, version, _ = struct.unpack("!IHH", start)
        stream.read(size - 8)
        if version != 3:
            stream.write(b"N")
            stream.flush()
stream.write(b"R" + struct.pack("!II", 8, 3))
stream.flush()
kind, size = struct.unpack("!cI", stream.read(5))
print(stream.read(size - 4).rstrip(b"\0").decode())
PY
  ) || { echo "the app does not sign in to the database server" >&2; exit 1; }
  [ "$password" = Kept-by-Deplo-2026 ] || { echo "the database server lost its password" >&2; exit 1; }
  ;;
esac
