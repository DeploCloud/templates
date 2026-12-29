#!/bin/sh
# The HTTP API switched on in the settings, and a login with an encrypted password in the vault, through that API.
set -eu
box=$3-xpipe-1
call() {
  docker exec -u abc "$box" curl -sS -m 60 "localhost:21721$1" -H "Content-Type: application/json" -H "Authorization: Bearer ${token:-}" --data "$2"
}
# The app is installed by the desktop at every new start, so it takes a while to answer.
connect() {
  for _ in $(seq 50); do
    key=$(docker exec "$box" cat /tmp/xpipe-abc/beacon-auth 2>/dev/null) &&
      token=$(call /handshake "{\"auth\": {\"type\": \"local\", \"authFileContent\": \"$key\"}, \"client\": {\"type\": \"api\", \"name\": \"kept\"}}" 2>/dev/null | jq -re .sessionToken 2>/dev/null) && return
    sleep 3
  done
  echo "XPipe does not start" >&2
  exit 1
}
ask() {
  answer=$(call "$1" "$2") && printf "%s" "$answer" | jq -ce "$3" || { echo "$4: $answer" >&2; exit 1; }
}
connect
case $1 in
seed)
  call /daemon/stop '{}' >/dev/null
  for _ in $(seq 30); do
    docker exec "$box" pgrep -x xpiped >/dev/null || break
    sleep 1
  done
  settings=/config/.xpipe/settings/preferences.json
  changed=$(docker exec "$box" sh -c "cat $settings 2>/dev/null || echo {}" | jq -c '.enableHttpApi = true')
  printf '%s' "$changed" | docker exec -i -u abc "$box" sh -c "mkdir -p ${settings%/*} && cat > $settings"
  docker exec -d -u abc "$box" bash -c 'while IFS= read -r -d "" v; do export "$v"; done < "/proc/$(pgrep -o plasmashell)/environ"; exec xpipe open'
  connect
  password=$(ask /secret/encrypt '{"value": "{\"type\": \"customCommand\", \"command\": \"echo Kept-by-Deplo-2026\"}"}' .encrypted "it does not encrypt")
  ask /connection/add "{\"name\": \"Kept login\", \"validate\": false, \"data\": {\"type\": \"localIdentity\", \"username\": \"keeper\", \"password\": $password}}" .store "it does not save the login" >/dev/null
  ;;
verify)
  id=$(ask /connection/query '{"categoryFilter": "**", "storeFilter": "**Kept login", "typeFilter": "*"}' '.found[0] // empty' "the login is gone")
  login=$(ask /connection/info "{\"stores\": [$id]}" '.infos[0].rawData | select(.username == "keeper") | .password' "the login lost its user")
  ask /secret/decrypt "{\"encrypted\": $login}" '.decrypted | select(contains("echo Kept-by-Deplo-2026"))' "the password cannot be read any more" >/dev/null
  ;;
esac
