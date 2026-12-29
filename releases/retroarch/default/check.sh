#!/bin/sh
# A setting, a saved game and an uploaded file. The running app itself says what it uses.
set -eu
url=$2
box=$3-retroarch-1
password=$(docker exec "$box" printenv PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
# The app answers on a port of its own for commands.
ask() {
  for _ in $(seq 60); do
    docker exec -i "$box" python3 - "$1" <<'PY' && return
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(2)
s.sendto(b"GET_CONFIG_PARAM " + sys.argv[1].encode(), ("127.0.0.1", 55355))
try:
    print(s.recv(8192).decode().strip("\0\n").split(" ", 2)[2])
except OSError:
    sys.exit(1)
PY
    sleep 1
  done
  return 1
}
case $1 in
seed)
  for _ in $(seq 60); do
    docker exec "$box" pgrep -x retroarch >/dev/null && break
    sleep 1
  done
  # It writes its settings when it leaves, so they change while it is not there. It then starts again by itself.
  docker exec -u abc "$box" sh -c '
    pkill -x retroarch
    while pgrep -x retroarch >/dev/null; do sleep 0.1; done
    file=/config/.config/retroarch/retroarch.cfg
    sed -i "/^network_cmd_enable/d; /^netplay_nickname/d" $file
    printf "network_cmd_enable = \"true\"\nnetplay_nickname = \"Kept keeper\"\n" >>$file'
  # What a game leaves, in the folder the app gives it.
  saves=$(ask savefile_directory)
  docker exec -u abc "$box" sh -c 'mkdir -p "$1" && printf "Kept save" >"$1/Kept game.srm"' sh "$saves"
  api upload -H "X-Upload-Path: kept.txt" -H "Content-Type: application/octet-stream" --data-binary "Kept file" >/dev/null
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "it does not ask for the password" >&2; exit 1; }
  [ "$(api files/kept.txt)" = "Kept file" ] || { echo "the uploaded file is gone" >&2; exit 1; }
  [ "$(ask netplay_nickname)" = "Kept keeper" ] || { echo "the setting is gone" >&2; exit 1; }
  [ "$(docker exec "$box" cat "$(ask savefile_directory)/Kept game.srm")" = "Kept save" ] || { echo "the saved game is gone" >&2; exit 1; }
  ;;
esac
