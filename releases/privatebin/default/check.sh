#!/bin/sh
# A paste that never expires and a comment on it, in the format the app's own page sends.
set -eu
url=$2
# Encrypted in the browser: to the server the text is only this.
text=S2VwdCBieSBEZXBsbywgYSB0ZXh0IG9ubHkgaXRzIHJlYWRlciBjYW4gb3Blbg==
answer=S2VwdCBieSBEZXBsbywgdGhlIGFuc3dlciB0byBpdA==
crypto='["a2VwdGtlcHRrZXB0a2VwdA==","a2VwdGtlcA==",310000,256,128,"aes","gcm","zlib"]'
api() {
  curl -fsS -m 30 -H "X-Requested-With: JSONHttpRequest" -H "Content-Type: application/json" "$@"
}
case $1 in
seed)
  paste=$(api -H "X-Forwarded-For: 192.0.2.1" "$url/" --data "{\"v\": 2, \"adata\": [$crypto, \"plaintext\", 1, 0], \"ct\": \"$text\", \"meta\": {\"expire\": \"never\"}}")
  id=$(echo "$paste" | jq -re 'select(.status == 0) | .id') || { echo "no paste: $paste" >&2; exit 1; }
  comment=$(api -H "X-Forwarded-For: 192.0.2.2" "$url/" --data "{\"v\": 2, \"adata\": $crypto, \"ct\": \"$answer\", \"meta\": {}, \"pasteid\": \"$id\", \"parentid\": \"$id\"}")
  echo "$comment" | jq -e '.status == 0' >/dev/null || { echo "no comment: $comment" >&2; exit 1; }
  ;;
verify)
  # The address of a paste is known only to who made it: its file has the same name.
  id=$(docker exec "$3-privatebin-1" find /srv/data -type f -name '????????????????.php' | head -n 1)
  id=$(basename "${id:-none}" .php)
  api "$url/?pasteid=$id" | jq -e --arg text "$text" --arg answer "$answer" '.ct == $text and .comments[0].ct == $answer' >/dev/null || { echo "the paste is gone" >&2; exit 1; }
  ;;
esac
