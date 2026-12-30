#!/bin/sh
# A new admin password, a workspace with an uploaded map layer and a style, through the app's own API.
set -eu
url=$2/geoserver
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
password=Kept-by-Deplo-2026
api() {
  path=$1
  shift
  curl -fsS -m 90 -u "admin:$password" -H "Accept: application/json" "$url/rest/$path" "$@"
}
style='<StyledLayerDescriptor version="1.0.0" xmlns="http://www.opengis.net/sld" xmlns:ogc="http://www.opengis.net/ogc"><NamedLayer><Name>kept</Name><UserStyle><Title>Kept style</Title><FeatureTypeStyle><Rule><PointSymbolizer><Graphic><Mark><WellKnownName>circle</WellKnownName><Fill><CssParameter name="fill">#2878c8</CssParameter></Fill></Mark><Size>20</Size></Graphic></PointSymbolizer></Rule></FeatureTypeStyle></UserStyle></NamedLayer></StyledLayerDescriptor>'
case $1 in
seed)
  password=$(docker exec "$3-geoserver-1" printenv GEOSERVER_ADMIN_PASSWORD)
  api security/self/password -X PUT -H "Content-Type: application/json" --data '{"newPassword": "Kept-by-Deplo-2026"}'
  password=Kept-by-Deplo-2026
  for _ in $(seq 10); do
    sleep 3
    ! api workspaces >/dev/null 2>&1 || break
  done
  api workspaces -H "Content-Type: application/json" --data '{"workspace": {"name": "kept"}}' >/dev/null
  # A shapefile with one place in it.
  python3 - "$work/kept.zip" <<'PY'
import struct, sys, zipfile
x, y, name = 9.19, 45.46, b"Kept place"
def header(words):
    return struct.pack(">7i", 9994, 0, 0, 0, 0, 0, words) + struct.pack("<2i8d", 1000, 1, x, y, x, y, 0, 0, 0, 0)
files = {
    "kept.shp": header(64) + struct.pack(">2i", 1, 10) + struct.pack("<i2d", 1, x, y),
    "kept.shx": header(54) + struct.pack(">2i", 50, 10),
    "kept.dbf": struct.pack("<4BIHH20x", 3, 126, 1, 4, 1, 65, 21) + struct.pack("<11sc4xBB14x", b"name", b"C", 20, 0) + b"\r " + name.ljust(20) + b"\x1a",
    "kept.prj": b'GEOGCS["GCS_WGS_1984",DATUM["D_WGS_1984",SPHEROID["WGS_1984",6378137.0,298.257223563]],PRIMEM["Greenwich",0.0],UNIT["Degree",0.0174532925199433]]',
}
with zipfile.ZipFile(sys.argv[1], "w") as layer:
    for file, data in files.items():
        layer.writestr(file, data)
PY
  api workspaces/kept/datastores/kept/file.shp -X PUT -H "Content-Type: application/zip" --data-binary "@$work/kept.zip"
  api "workspaces/kept/styles?name=kept" -H "Content-Type: application/vnd.ogc.sld+xml" --data "$style" >/dev/null
  api layers/kept:kept -X PUT -H "Content-Type: application/json" --data '{"layer": {"defaultStyle": {"name": "kept", "workspace": "kept"}}}'
  ;;
verify)
  api workspaces >"$work/answer" || { echo "cannot log in" >&2; exit 1; }
  jq -e '.workspaces.workspace | any(.[]; .name == "kept")' "$work/answer" >/dev/null || { echo "the workspace is gone" >&2; exit 1; }
  api layers/kept:kept | jq -e '.layer.defaultStyle.name == "kept:kept"' >/dev/null || { echo "the layer or its style is gone: $(api layers/kept:kept)" >&2; exit 1; }
  api workspaces/kept/styles/kept.sld -H "Accept: */*" | grep -q "Kept style" || { echo "the style lost its content" >&2; exit 1; }
  curl -fsS -m 60 "$url/kept/ows?service=WFS&version=1.0.0&request=GetFeature&typeName=kept:kept&outputFormat=application/json" |
    jq -e '.features[0] | .properties.name == "Kept place" and .geometry.coordinates == [9.19, 45.46]' >/dev/null || { echo "the layer lost its places" >&2; exit 1; }
  curl -fsS -m 60 -o "$work/map.png" "$url/kept/wms?service=WMS&version=1.1.0&request=GetMap&layers=kept:kept&bbox=9,45,10,46&width=64&height=64&srs=EPSG:4326&format=image/png"
  grep -qa PNG "$work/map.png" || { echo "the map does not draw: $(cat "$work/map.png")" >&2; exit 1; }
  ;;
esac
