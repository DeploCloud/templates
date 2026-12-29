#!/bin/sh
# A finished download with its file, through the app's own API. The site it downloads from is this script, in its container.
set -eu
url=$2
gopeed=$3-gopeed-1
token=$(docker exec "$gopeed" printenv GOPEED_APITOKEN)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "X-Api-Token: $token" "$url/$path" "$@"
}
done_task() { api "api/v1/tasks?status=done" | jq -re 'first(.data[] | select(.meta.opts.name == "kept.txt")) | .id'; }
case $1 in
seed)
  docker exec -d "$gopeed" timeout 60 nc -lk -p 8099 -e sh -c 'while read -r line && [ ${#line} -gt 1 ]; do :; done; printf "HTTP/1.1 200 OK\r\nContent-Length: 9\r\nConnection: close\r\n\r\nKept file"'
  sleep 1
  answer=$(api api/v1/tasks --data '{"req": {"url": "http://127.0.0.1:8099/kept.txt"}, "opts": {"name": "kept.txt"}}')
  for _ in $(seq 30); do
    done_task >/dev/null 2>&1 && exit 0
    sleep 1
  done
  echo "the download never ended: $answer, $(api api/v1/tasks)" >&2
  exit 1
  ;;
verify)
  id=$(done_task) || { echo "the download is gone" >&2; exit 1; }
  [ "$(api "fs/tasks/$id/kept.txt")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
