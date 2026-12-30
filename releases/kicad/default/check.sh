#!/bin/sh
# A board uploaded from the page and saved by the app itself, and the password of its page.
set -eu
url=$2
box=$3-kicad-1
password=$(docker exec "$box" printenv PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" "$url/api/$path" "$@"
}
kicad() { docker exec -u abc -e HOME=/config "$box" kicad-cli "$@" 2>&1; }
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "the page asks for no password" >&2; exit 1; }
curl -fsS -m 30 -o /dev/null -u "admin:$password" "$url/" || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api upload -H "X-Upload-Path: kept.kicad_pcb" -H "Content-Type: application/octet-stream" --data-binary @- >/dev/null <<'PCB'
(kicad_pcb (version 20240108) (generator "pcbnew") (generator_version "8.0")
  (general (thickness 1.6))
  (paper "A4")
  (layers (0 "F.Cu" signal) (31 "B.Cu" signal) (37 "F.SilkS" user) (44 "Edge.Cuts" user))
  (setup (pad_to_mask_clearance 0))
  (net 0 "")
  (gr_rect (start 100 100) (end 140 130) (stroke (width 0.1) (type default)) (fill none) (layer "Edge.Cuts") (uuid "6c1f2b0e-0000-4000-8000-000000000001"))
  (footprint "Kept:Part" (layer "F.Cu") (uuid "6c1f2b0e-0000-4000-8000-000000000002") (at 120 115)
    (property "Reference" "R42" (at 0 -2 0) (layer "F.SilkS") (uuid "6c1f2b0e-0000-4000-8000-000000000003") (effects (font (size 1 1) (thickness 0.15))))
    (property "Value" "Kept-part" (at 0 2 0) (layer "F.SilkS") (uuid "6c1f2b0e-0000-4000-8000-000000000004") (effects (font (size 1 1) (thickness 0.15))))
    (attr smd)
    (pad "1" smd rect (at 0 0) (size 1 1) (layers "F.Cu") (uuid "6c1f2b0e-0000-4000-8000-000000000005")))
)
PCB
  board=$(docker exec "$box" find /config -name kept.kicad_pcb)
  saved=$(kicad pcb upgrade --force "$board") || { echo "the app does not save the board: $saved" >&2; exit 1; }
  ;;
verify)
  api files/kept.kicad_pcb | grep -q '(generator_version "10' || { echo "the board is gone" >&2; exit 1; }
  board=$(docker exec "$box" find /config -name kept.kicad_pcb)
  found=$(kicad pcb export pos --output /tmp/kept.csv --format csv --units mm "$board") || { echo "the board does not open: $found" >&2; exit 1; }
  docker exec "$box" cat /tmp/kept.csv | grep R42 | grep -q Kept-part || { echo "the board lost its part: $(docker exec "$box" cat /tmp/kept.csv)" >&2; exit 1; }
  ;;
esac
