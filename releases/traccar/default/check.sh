#!/bin/sh
# The first account, then a device with a photo, an access token and the position it sent, through the app's own API.
set -eu
url=$2
tracker=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-traccar-1"):5055
jar=$(mktemp)
photo=$(mktemp)
trap 'rm -f "$jar" "$photo"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$photo"
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
login() { api session -d email=keeper@example.com -d password=Kept-by-Deplo-2026 >/dev/null || { echo "cannot log in" >&2; exit 1; }; }
position() { api "positions?deviceId=$1&from=2026-01-01T00:00:00Z&to=2026-01-02T00:00:00Z" | jq -e 'any(.[]; .latitude == 45.5 and .longitude == 9.25)' >/dev/null; }
json="Content-Type: application/json"
case $1 in
seed)
  api users -H "$json" --data '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  login
  token=$(api session/token -d expiration=2099-01-01T00:00:00Z)
  device=$(api devices -H "$json" --data "{\"name\": \"Kept device\", \"uniqueId\": \"kept\", \"attributes\": {\"token\": \"$token\"}}" | jq -re .id)
  api "devices/$device/image" -H "Content-Type: image/png" --data-binary "@$photo" >/dev/null
  curl -fsS -m 30 "$tracker/?id=kept&lat=45.5&lon=9.25&timestamp=2026-01-01T12:00:00Z"
  for _ in $(seq 15); do
    ! position "$device" || break
    sleep 2
  done
  ;;
verify)
  login
  device=$(api devices | jq -ce '.[] | select(.name == "Kept device" and .uniqueId == "kept")') || { echo "the device is gone" >&2; exit 1; }
  position "$(echo "$device" | jq -r .id)" || { echo "its position is gone" >&2; exit 1; }
  api media/kept/device.png | cmp -s - "$photo" || { echo "its photo is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: Bearer $(echo "$device" | jq -r .attributes.token)" "$url/api/devices" | jq -e 'length == 1' >/dev/null || { echo "the access token does not work any more" >&2; exit 1; }
  ;;
esac
