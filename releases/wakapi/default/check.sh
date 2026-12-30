#!/bin/sh
# An account, the coding time an editor sent with its key, and a label on the project.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" "$url/$path" "$@"
}
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Basic $(printf %s "$key" | base64 -w 0)" "$url/api/$path" "$@"
}
login() {
  web login -o /dev/null -d username=keeper -d password=Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }
  key=$(web settings | grep -o 'id="api-key-container"[^>]*' | sed 's/.*value="\([^"]*\)".*/\1/')
  [ -n "$key" ] || { echo "the account has no key" >&2; exit 1; }
}
case $1 in
seed)
  web signup -o /dev/null -d username=keeper -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d password_repeat=Kept-by-Deplo-2026 -d location=UTC
  login
  now=$(date +%s)
  beat() { echo "{\"entity\": \"/kept/kept.go\", \"type\": \"file\", \"category\": \"coding\", \"project\": \"Kept project\", \"language\": \"Go\", \"is_write\": true, \"time\": $1}"; }
  api users/current/heartbeats.bulk -o /dev/null -H "Content-Type: application/json" --data "[$(beat $((now - 180))), $(beat $((now - 120))), $(beat $((now - 60)))]"
  web settings -o /dev/null -d action=add_label --data-urlencode "key=Kept project" --data-urlencode "value=Kept label"
  ;;
verify)
  login
  summary=$(api "summary?interval=any")
  echo "$summary" | jq -e 'any(.projects[]; .key == "Kept project" and .total >= 120)' >/dev/null || { echo "the coding time is gone: $summary" >&2; exit 1; }
  echo "$summary" | jq -e 'any(.labels[]; .key == "Kept label")' >/dev/null || { echo "the label is gone: $summary" >&2; exit 1; }
  ;;
esac
