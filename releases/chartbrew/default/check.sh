#!/bin/sh
# A project with an uploaded logo, and a database connection with its password and an encrypted certificate file.
set -eu
api=http://$(docker inspect "$3-chartbrew-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):4019
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
token=
call() {
  path=$1
  shift
  curl -sS --fail-with-body -m 30 -H "Authorization: Bearer $token" "$api/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
json="Content-Type: application/json"
# The page answers before the API does.
for _ in $(seq 60); do
  curl -s -m 5 -o /dev/null "$api/" && break
  sleep 2
done
if [ "$1" = seed ]; then
  call user -H "$json" --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
fi
token=$(call user/login -H "$json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
team=$(call team | jq -re '.[0].id')
case $1 in
seed)
  project=$(call project -H "$json" --data "{\"name\": \"Kept project\", \"team_id\": $team}" | jq -re .id)
  echo "$png" | base64 -d >"$work/kept.png"
  call "project/$project/logo" -F "file=@$work/kept.png;type=image/png" >/dev/null
  connection=$(call "team/$team/connections" -H "$json" --data '{"name": "Kept connection", "type": "postgres", "subType": "postgres", "host": "kept.example.com", "port": "5432", "dbName": "kept", "username": "keeper", "password": "kept-secret"}' | jq -re .id)
  echo "Kept certificate" >"$work/kept.pem"
  call "team/$team/connections/$connection/files" -F "sslCa=@$work/kept.pem" >/dev/null
  ;;
verify)
  logo=$(call "team/$team" | jq -re '.Projects[] | select(.name == "Kept project") | .logo') || { echo "the project is gone: $(call "team/$team")" >&2; exit 1; }
  [ "$(call "$logo" | base64 -w 0)" = "$png" ] || { echo "its logo is gone" >&2; exit 1; }
  connection=$(call "team/$team/connections" | jq -re '.[] | select(.name == "Kept connection") | .id') || { echo "the connection is gone" >&2; exit 1; }
  call "team/$team/connections/$connection" | jq -e '.password == "kept-secret"' >/dev/null || { echo "its password is gone" >&2; exit 1; }
  # A copy of a connection has a certificate only when the file is still there.
  copy=$(call "team/$team/connections/$connection/duplicate" -H "$json" --data '{"name": "Copy"}')
  call "team/$team/connections/$(echo "$copy" | jq -re .id)" -X DELETE >/dev/null
  echo "$copy" | jq -e .sslCa >/dev/null || { echo "its certificate is gone" >&2; exit 1; }
  ;;
esac
