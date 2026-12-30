#!/bin/sh
# The first setup in the browser, a tab with its uploaded icon, through the app's own API.
# The app itself comes from GitHub at every start.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/api/v2/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  key=$(openssl rand -hex 10)
  # The folder the setup page suggests.
  folder=$(api page/wizard | jq -r .response.data | grep -o 'wizard-suggested-path">[^<]*' | cut -d '>' -f 2)
  json wizard --data "{\"license\": \"personal\", \"username\": \"keeper\", \"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026\", \"hashKey\": \"$(openssl rand -hex 10)\",
    \"registrationPassword\": \"Kept-by-Deplo-2026\", \"api\": \"$key\", \"dbName\": \"kept\", \"dbPath\": \"$folder\", \"driver\": \"sqlite3\"}" >/dev/null
  echo "$picture" | base64 -d | api image -H "Token: $key" -F "file=@-;filename=kept.png;type=image/png" >/dev/null
  json tabs -H "Token: $key" --data '{"name": "Kept tab", "url": "https://kept.example.com", "image": "data/userTabs/kept.png", "enabled": 1}' >/dev/null
  ;;
verify)
  json login --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
  image=$(api tabs | jq -re '[.response.data.tabs[] | select(.name == "Kept tab" and .url == "https://kept.example.com")][0].image') || { echo "the tab is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 30 "$url/$image" | base64 -w 0)" = "$picture" ] || { echo "its icon is gone" >&2; exit 1; }
  ;;
esac
