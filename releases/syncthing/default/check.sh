#!/bin/sh
# A shared folder with a file and the phone it syncs with, through the app's own API. The folder's name holds the
# server's own ID: with another one no paired device would know it any more.
set -eu
password=$(docker exec "$3-syncthing-1" printenv GUI_PASSWORD)
url=$2
phone=P56IOI7-MZJNU2Y-IQGDREY-DM2MGTI-MGL3BXN-PQ6W5BM-TBBZ4TJ-XZWICQ2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "X-$(awk '$6 ~ /^CSRF-Token/ {print $6}' "$jar" | tail -n 1): $(awk '$6 ~ /^CSRF-Token/ {print $7}' "$jar" | tail -n 1)" "$url/rest/$path" "$@"
}
curl -fsS -m 30 -c "$jar" "$url/" >/dev/null
api noauth/auth/password -H "Content-Type: application/json" --data "{\"username\": \"admin\", \"password\": \"$password\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
curl -fsS -m 30 -b "$jar" -c "$jar" "$url/" >/dev/null
id=$(api system/status | jq -re .myID)
case $1 in
seed)
  api "config/devices/$phone" -X PUT --data "{\"deviceID\": \"$phone\", \"name\": \"Kept phone\"}"
  docker exec -u 1000 "$3-syncthing-1" sh -c 'mkdir -p /var/syncthing/kept && echo "Kept file" >/var/syncthing/kept/kept.txt'
  api config/folders/kept -X PUT --data "{\"id\": \"kept\", \"label\": \"Kept by $id\", \"path\": \"/var/syncthing/kept\", \"devices\": [{\"deviceID\": \"$id\"}, {\"deviceID\": \"$phone\"}]}"
  for _ in $(seq 15); do
    api "db/file?folder=kept&file=kept.txt" >/dev/null 2>&1 && break
    sleep 2
  done
  ;;
verify)
  api config/devices | jq -e --arg phone "$phone" '.[] | select(.deviceID == $phone and .name == "Kept phone")' >/dev/null || { echo "the paired phone is gone" >&2; exit 1; }
  label=$(api config/folders | jq -re '.[] | select(.id == "kept") | .label') || { echo "the folder is gone" >&2; exit 1; }
  [ "$label" = "Kept by $id" ] || { echo "the server is another device now: $id, not $label" >&2; exit 1; }
  for _ in $(seq 15); do
    size=$(api "db/file?folder=kept&file=kept.txt" 2>/dev/null | jq -re .local.size) && break
    sleep 2
  done
  [ "${size:-}" = 10 ] || { echo "the file is not shared any more" >&2; exit 1; }
  docker exec "$3-syncthing-1" grep -q "Kept file" /var/syncthing/kept/kept.txt
  ;;
esac
