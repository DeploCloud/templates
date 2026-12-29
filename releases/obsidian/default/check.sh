#!/bin/sh
# A vault with a note, written and read back by the running app through its own command line.
set -eu
url=$2
box=$3-obsidian-1
password=$(docker exec "$box" printenv PASSWORD)
# The command line finds the app through a socket in the app's own runtime folder.
notes() {
  docker exec -u abc -e HOME=/config -w "/config/Kept vault" "$box" sh -c '
    export "$(tr "\0" "\n" <"/proc/$(pgrep -o -x obsidian)/environ" | grep ^XDG_RUNTIME_DIR=)"
    exec timeout 20 /opt/obsidian/obsidian-cli "$@"' sh "$@"
}
# The first answers come before the vault is open.
wait_for() {
  for _ in $(seq 40); do
    text=$(notes read path=Kept.md 2>&1) && case $text in *"Kept text"*) return ;; esac
    sleep 2
  done
  return 1
}
case $1 in
seed)
  # What choosing a folder in the first window and allowing the command line in the settings write.
  docker exec -u abc "$box" sh -c 'mkdir -p "/config/Kept vault" /config/.config/obsidian'
  docker exec "$box" pkill -f /opt/obsidian/obsidian || true
  sleep 2
  echo '{"vaults": {"6b657074206b6570": {"path": "/config/Kept vault", "ts": 1767225600000, "open": true}}, "cli": true}' |
    docker exec -i -u abc "$box" sh -c 'cat >/config/.config/obsidian/obsidian.json'
  docker exec "$box" pkill -f /opt/obsidian/obsidian || true
  for _ in $(seq 40); do
    notes create name=Kept content="Kept text" 2>&1 | grep -q "Created" && break
    sleep 2
  done
  wait_for || { echo "it did not write the note: $text" >&2; exit 1; }
  ;;
verify)
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "it does not ask for the password" >&2; exit 1; }
  curl -fsS -m 30 -o /dev/null -u "admin:$password" "$url/" || { echo "cannot sign in" >&2; exit 1; }
  docker exec "$box" test -d "/config/Kept vault" || { echo "the vault is gone" >&2; exit 1; }
  wait_for || { echo "the note is gone: $text" >&2; exit 1; }
  ;;
esac
