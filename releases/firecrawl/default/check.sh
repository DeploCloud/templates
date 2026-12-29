#!/bin/sh
# A crawled page, read again through the app's own API. Only the queue still knows the crawl's ID.
set -eu
key=$(docker exec "$3-firecrawl-gateway-1" printenv FIRECRAWL_API_KEY)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/v2/$path" "$@"
}
kept() {
  api "crawl/$1" | jq -e '.status == "completed" and any(.data[]; .markdown | contains("iana.org"))' >/dev/null
}
case $1 in
seed)
  id=$(api crawl --data '{"url": "https://example.com", "limit": 1, "scrapeOptions": {"formats": ["markdown"]}}' | jq -re .id)
  for _ in $(seq 40); do
    kept "$id" && exit
    sleep 3
  done
  echo "the crawl did not end: $(api "crawl/$id")" >&2
  exit 1
  ;;
verify)
  id=$(docker exec "$3-firecrawl-redis-1" redis-cli --scan --pattern 'crawl:*' | grep -oE '^crawl:[0-9a-f-]{36}$' | head -n 1 | cut -d : -f 2)
  [ -n "$id" ] || { echo "the crawl is gone" >&2; exit 1; }
  kept "$id" || { echo "its page is gone" >&2; exit 1; }
  ;;
esac
