#!/bin/sh
# A project file, a setting and an extension, read back signed in.
set -eu
url=$2
box=$3-code-server-1
password=$(docker exec "$box" printenv PASSWORD)
jar=$(mktemp)
pack=$(mktemp)
trap 'rm -f "$jar" "$pack"' EXIT
file() { curl -fsS -m 30 -b "$jar" "$url/vscode-remote-resource?path=/home/coder/$1"; }
case $1 in
seed)
  docker exec "$box" sh -c 'mkdir -p ~/project ~/.local/share/code-server/User && echo "Kept file" >~/project/kept.txt &&
    echo "{\"editor.tabSize\": 7}" >~/.local/share/code-server/User/settings.json'
  python3 - "$pack" <<'PY'
import json, sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as pack:
    pack.writestr("extension/package.json", json.dumps({"name": "extension", "publisher": "kept", "version": "1.0.0", "engines": {"vscode": "*"}}))
    pack.writestr("extension.vsixmanifest", "<PackageManifest/>")
PY
  docker exec -i "$box" sh -c 'cat >/tmp/kept.vsix' <"$pack"
  docker exec "$box" code-server --install-extension /tmp/kept.vsix >/dev/null
  ;;
verify)
  curl -fsS -m 30 -c "$jar" -o /dev/null "$url/login" --data-urlencode "password=$password"
  [ "$(file project/kept.txt)" = "Kept file" ] || { echo "the project file is gone" >&2; exit 1; }
  file .local/share/code-server/User/settings.json | jq -e '."editor.tabSize" == 7' >/dev/null || { echo "the setting is gone" >&2; exit 1; }
  docker exec "$box" code-server --list-extensions | grep -qx kept.extension || { echo "the extension is gone" >&2; exit 1; }
  ;;
esac
