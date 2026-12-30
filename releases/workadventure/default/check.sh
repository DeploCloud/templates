#!/bin/sh
# A map uploaded to the map storage and a variable its room remembers, through the app's own APIs.
set -eu
url=$2
token=$(docker exec "$3-workadventure-map-storage-1" printenv AUTHENTICATION_TOKEN)
map='{"width": 1, "height": 1, "tilewidth": 32, "tileheight": 32, "infinite": false, "orientation": "orthogonal", "renderorder": "right-down", "type": "map", "version": "1.9", "tiledversion": "1.9.2",
  "nextlayerid": 4, "nextobjectid": 2, "tilesets": [], "properties": [{"name": "mapName", "type": "string", "value": "Kept map"}], "layers": [
  {"id": 1, "name": "start", "type": "tilelayer", "width": 1, "height": 1, "data": [0], "opacity": 1, "visible": true, "x": 0, "y": 0},
  {"id": 2, "name": "floorLayer", "type": "objectgroup", "draworder": "topdown", "opacity": 1, "visible": true, "x": 0, "y": 0, "objects": [
    {"id": 1, "name": "kept", "class": "variable", "type": "", "x": 0, "y": 0, "width": 0, "height": 0, "rotation": 0, "visible": true, "point": true, "properties": [{"name": "persist", "type": "bool", "value": true}]}]}]}'
# The API the app has for its rooms, spoken inside its own network.
room() {
  docker exec "$3-workadventure-back-1" node -e '
    const grpc = require("/usr/src/node_modules/@grpc/grpc-js");
    const text = (tag, value) => Buffer.concat([Buffer.from([tag << 3 | 2, value.length]), Buffer.from(value)]);
    const room = text(1, "http://app.example.com/_/global/workadventure-map-storage:3000/kept.tmj");
    const [, method, value] = process.argv;
    const request = Buffer.concat([room, text(2, "kept"), ...(value ? [text(3, text(3, value))] : [])]);
    new grpc.Client("127.0.0.1:50051", grpc.credentials.createInsecure()).makeUnaryRequest("/RoomManager/" + method, (x) => x, (x) => x, request, (error, answer) => {
      if (error) console.error(error.message);
      else console.log(answer.subarray(2).toString());
      process.exit(error ? 1 : 0);
    });' "$1" "$2"
}
case $1 in
seed)
  curl -fsS -m 60 -X PUT -H "Host: app.example.com" -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/map-storage/kept.tmj" --data "$map" >/dev/null
  room saveVariable "Kept value" "$3" >/dev/null
  ;;
verify)
  curl -fsS -m 30 -H "Host: app.example.com" "$url/map-storage/kept.tmj" | jq -e '.properties[0].value == "Kept map"' >/dev/null || { echo "the map is gone" >&2; exit 1; }
  value=$(room readVariable "" "$3") || { echo "the room does not open" >&2; exit 1; }
  [ "$value" = "Kept value" ] || { echo "the room forgot its variable: $value" >&2; exit 1; }
  ;;
esac
