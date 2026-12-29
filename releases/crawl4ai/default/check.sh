#!/bin/sh
# It keeps nothing: a page turned into markdown proves that it and its browser work.
set -eu
token=$(docker exec "$3-crawl4ai-1" printenv CRAWL4AI_API_TOKEN)
result=$(curl -fsS -m 90 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$2/crawl" --data '{"urls": ["raw:<html><body><h1>Kept title</h1><p>Kept text</p></body></html>"]}')
printf '%s' "$result" | jq -e '.success and (.results[0].markdown.raw_markdown | contains("# Kept title\nKept text"))' >/dev/null || { echo "no markdown: $result" >&2; exit 1; }
