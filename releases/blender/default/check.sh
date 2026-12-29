#!/bin/sh
# A scene and a preference, saved by the app itself in its container, and the password of its page.
set -eu
url=$2
blender=$3-blender-1
password=$(docker exec "$blender" printenv PASSWORD)
run() {
  docker exec -u abc -e HOME=/config "$blender" sh -c 'PATH=$PATH:/blender exec blender --background --python-exit-code 1 "$@"' sh "$@" 2>&1
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "the page asks for no password" >&2; exit 1; }
curl -fsS -m 30 -o /dev/null -u "admin:$password" "$url/" || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  log=$(run --python-expr 'import bpy
bpy.data.objects["Cube"].name = "Kept cube"
bpy.data.objects["Kept cube"].location = (4, 2, 0)
bpy.ops.wm.save_as_mainfile(filepath="/config/kept.blend")
bpy.context.preferences.filepaths.render_output_directory = "/config/kept"
bpy.ops.wm.save_userpref()') || { echo "$log" >&2; exit 1; }
  ;;
verify)
  log=$(run /config/kept.blend --python-expr 'import bpy
assert tuple(bpy.data.objects["Kept cube"].location) == (4, 2, 0), "the scene is gone"
assert bpy.context.preferences.filepaths.render_output_directory == "/config/kept", "the preference is gone"
print("Kept scene")') || { echo "$log" | tail -n 5 >&2; exit 1; }
  echo "$log" | grep -q "Kept scene" || { echo "the scene does not open: $log" >&2; exit 1; }
  ;;
esac
