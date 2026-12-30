#!/bin/sh
# A finished download and the saved password of a site, through the app's own API. The file is the app's own page, so
# nothing outside is needed, and the password is the file's SHA-256.
set -eu
url=$2
token=$(docker exec "$3-fluxdown-1" printenv FLUXDOWN_TOKEN)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
task() { api v1/tasks | jq -c '[.. | objects | select(.fileName? == "kept.html")][0] // empty'; }
sum() { api "web/files/tasks/$(echo "$1" | jq -re .taskId)" | sha256sum | cut -d ' ' -f 1; }
case $1 in
seed)
  api v1/tasks --data '{"url": "http://127.0.0.1:17800/", "fileName": "kept.html"}' >/dev/null
  for _ in $(seq 30); do
    task=$(task)
    echo "$task" | jq -e '.status == 3' >/dev/null && break
    sleep 2
  done
  echo "$task" | jq -e '.status == 3 and .downloadedBytes > 0' >/dev/null || { echo "the download did not finish: $task" >&2; exit 1; }
  api v1/site-auth -X PUT --data "{\"site\": \"kept.example.com\", \"user\": \"keeper\", \"pass\": \"$(sum "$task")\"}" >/dev/null
  ;;
verify)
  task=$(task)
  [ -n "$task" ] || { echo "the download is gone" >&2; exit 1; }
  password=$(api v1/site-auth/kept.example.com | jq -re 'select(.user == "keeper") | .pass') || { echo "the saved password is gone" >&2; exit 1; }
  [ "$(sum "$task")" = "$password" ] || { echo "the downloaded file is gone" >&2; exit 1; }
  ;;
esac
