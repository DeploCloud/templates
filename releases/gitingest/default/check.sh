#!/bin/sh
# It keeps nothing: the page, and the digest it makes of a small repository on GitHub, are all there is.
set -eu
curl -fsS -m 30 "$2/" | grep -q "Gitingest" || { echo "the page is not the app's" >&2; exit 1; }
answer=$(curl -sS -m 120 "$2/api/ingest" -H "Content-Type: application/json" \
  --data '{"input_text": "https://github.com/octocat/Hello-World", "max_file_size": 100, "pattern_type": "exclude", "pattern": ""}')
printf "%s" "$answer" | jq -e '.content | contains("Hello World!")' >/dev/null || { echo "it makes no digest: $answer" >&2; exit 1; }
