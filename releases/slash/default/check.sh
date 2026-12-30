#!/bin/sh
# An account, a collection with a shortcut, and the access token of the browser extension, which the shortcut's link holds.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-none}" -H "Content-Type: application/json" "$url/api/v2/$path" "$@"
}
# These two calls read the address only, and answer with the session in a header, Grpc-Metadata-Set-Cookie.
sign() { api "auth/$1?email=keeper@example.com&nickname=Keeper&password=Kept-by-Deplo-2026" -X POST -o /dev/null -D - | tr -d '\r' | sed -n 's/^[^ ]*set-cookie: slash.access-token=\([^;]*\);.*/\1/Ip'; }
case $1 in
seed)
  token=$(sign signup)
  user=$(api auth/status -X POST | jq -re .user.id)
  key=$(api "users/$user/access_tokens" --data "{\"id\": $user, \"description\": \"Kept token\"}" | jq -re .accessToken.accessToken)
  shortcut=$(api shortcuts --data "{\"name\": \"kept\", \"link\": \"https://example.com/$key\", \"title\": \"Kept shortcut\", \"tags\": [\"kept\"], \"description\": \"Kept text\", \"visibility\": \"WORKSPACE\"}" | jq -re .shortcut.id)
  api collections --data "{\"name\": \"kept\", \"title\": \"Kept collection\", \"description\": \"Kept text\", \"shortcutIds\": [$shortcut], \"visibility\": \"WORKSPACE\"}" >/dev/null
  ;;
verify)
  token=$(sign signin)
  user=$(api auth/status -X POST) || { echo "cannot log in" >&2; exit 1; }
  echo "$user" | jq -e '.user.email == "keeper@example.com" and .user.nickname == "Keeper" and .user.role == "ADMIN"' >/dev/null || { echo "the account changed" >&2; exit 1; }
  shortcut=$(api shortcuts | jq -ce '.shortcuts[] | select(.name == "kept" and .title == "Kept shortcut" and .tags == ["kept"] and .description == "Kept text")') || { echo "the shortcut is gone" >&2; exit 1; }
  api collections | jq -e --argjson id "$(echo "$shortcut" | jq .id)" 'any(.collections[]; .title == "Kept collection" and .shortcutIds == [$id])' >/dev/null || { echo "the collection is gone" >&2; exit 1; }
  token=$(echo "$shortcut" | jq -re '.link | ltrimstr("https://example.com/")')
  api shortcuts | jq -e 'any(.shortcuts[]; .name == "kept")' >/dev/null || { echo "the access token is gone" >&2; exit 1; }
  ;;
esac
