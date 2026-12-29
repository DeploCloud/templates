#!/bin/sh
# A user, a collection with a vector and its text through the REST API, and the console's own admin account.
set -eu
url=$2
milvus=$3-milvus-1
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  answer=$(docker exec "$milvus" curl -fsS -m 60 -H "Authorization: Bearer $1" -H "Content-Type: application/json" "http://localhost:19530/v2/vectordb/$2" --data "$3")
  printf '%s' "$answer" | jq -ce 'select(.code == 0) | .data' || { echo "$2: $answer" >&2; return 1; }
}
# Signed in, the console answers its page and no longer sends to the login.
console() {
  curl -fsS -m 30 -o /dev/null -b "$jar" -c "$jar" -H "Accept: text/html" -H "Origin: $url" "$url/login" \
    -d "action=$1" -d returnTo=/ -d username=keeper -d password=Kept-by-Deplo-2026 &&
    [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -b "$jar" -H "Accept: text/html" "$url/")" = 200 ]
}
keeper=keeper:Kept-by-Deplo-2026
case $1 in
seed)
  console setup || { echo "the console accepts no first admin" >&2; exit 1; }
  root=root:$(docker exec "$milvus" printenv MILVUS_ROOT_PASSWORD)
  api "$root" users/create '{"userName": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  api "$root" users/grant_role '{"userName": "keeper", "roleName": "admin"}' >/dev/null
  api "$keeper" collections/create '{"collectionName": "kept", "dimension": 4}' >/dev/null
  api "$keeper" entities/insert '{"collectionName": "kept", "data": [{"id": 1, "vector": [0.1, 0.2, 0.3, 0.4], "text": "Kept text"}]}' >/dev/null
  api "$keeper" collections/flush '{"collectionName": "kept"}' >/dev/null
  ;;
verify)
  api "$keeper" entities/search '{"collectionName": "kept", "data": [[0.1, 0.2, 0.3, 0.4]], "limit": 1, "outputFields": ["text"], "consistencyLevel": "Strong"}' |
    jq -e '.[0].text == "Kept text"' >/dev/null || { echo "the vector is gone" >&2; exit 1; }
  console login || { echo "the console's account is gone" >&2; exit 1; }
  ;;
esac
