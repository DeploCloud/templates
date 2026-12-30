#!/bin/sh
# A capture address with its own answer and a request it received, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-webhook-site-auth-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/token$path" "$@"
}
case $1 in
seed)
  id=$(api "" --data '{"default_status": 202, "default_content": "Kept answer", "default_content_type": "text/plain"}' | jq -re .uuid)
  [ "$(curl -fsS -m 30 "$url/$id?kept=1" --data "Kept request")" = "Kept answer" ] || { echo "the address does not answer" >&2; exit 1; }
  ;;
verify)
  # Only a browser remembers its addresses: the app cannot list them.
  for id in $(docker exec "$3-webhook-site-redis-1" redis-cli --scan --pattern '*token:*' | grep -oE '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}' | sort -u); do
    api "/$id" | jq -e '.default_content == "Kept answer" and .default_status == 202' >/dev/null || continue
    api "/$id/requests" | jq -e 'any(.data[]; .content == "Kept request" and .method == "POST" and .query.kept == "1")' >/dev/null && exit 0
    echo "the request it received is gone" >&2
    exit 1
  done
  echo "the address is gone" >&2
  exit 1
  ;;
esac
