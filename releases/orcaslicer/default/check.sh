#!/bin/sh
# A model uploaded from the page, and the project the app makes of it.
set -eu
url=$2
box=$3-orcaslicer-1
password=$(docker exec "$box" printenv PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/api/$path" "$@"
}
slicer() { timeout 120 docker exec -u abc -e HOME=/config -e DISPLAY=:0 "$box" /opt/orcaslicer/AppRun "$@" 2>&1; }
api files/ >/dev/null 2>&1 || curl -fsS -m 30 -o /dev/null -u "admin:$password" "$url/" || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  python3 - <<'PY' | api upload -H "X-Upload-Path: kept.stl" -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null
from itertools import product
corners = list(product((0, 20), repeat=3))
sides = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
print("solid kept")
for a, b, c, d in sides:
    for triangle in ((a, b, c), (a, c, d)):
        print("facet normal 0 0 0\nouter loop")
        for i in triangle:
            print("vertex", *corners[i])
        print("endloop\nendfacet")
print("endsolid kept")
PY
  model=$(docker exec "$box" find /config -name kept.stl)
  slicer --export-3mf "$(dirname "$model")/kept.3mf" "$model" >&2
  ;;
verify)
  api files/kept.stl | grep -q "solid kept" || { echo "the uploaded model is gone" >&2; exit 1; }
  project=$(docker exec "$box" find /config -name kept.3mf)
  [ -n "$project" ] || { echo "the project is gone" >&2; exit 1; }
  found=$(slicer --info "$project")
  echo "$found" | grep -q "size_x = 20" || { echo "the project does not open: $found" >&2; exit 1; }
  ;;
esac
