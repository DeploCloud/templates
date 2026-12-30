#!/bin/sh
# A website, a visit it counted and a permanent token, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-ackee-1" printenv ACKEE_PASSWORD)
api() {
  answer=$(jq -n --arg query "$1" '{$query}' | curl -fsS -m 30 -H "Content-Type: application/json" -H "Authorization: Bearer ${token:-}" \
    -A "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0" "$url/api" --data @-)
  echo "$answer" | jq -e 'select(.errors == null) | .data' || { echo "$answer" >&2; return 1; }
}
token=$(api "mutation { createToken(input: {username: \"admin\", password: \"$password\"}) { payload { id } } }" | jq -re .createToken.payload.id) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  id=$(api 'mutation { createDomain(input: {title: "kept.example.com"}) { payload { id } } }' | jq -re .createDomain.payload.id)
  api "mutation { createRecord(domainId: \"$id\", input: {siteLocation: \"https://kept.example.com/kept\", siteLanguage: \"en\"}) { success } }" >/dev/null
  api 'mutation { createPermanentToken(input: {title: "Kept token"}) { success } }' >/dev/null
  ;;
verify)
  token=$(api '{ permanentTokens { id title } }' | jq -re '.permanentTokens[] | select(.title == "Kept token") | .id') || { echo "the permanent token is gone" >&2; exit 1; }
  sites=$(api '{ domains { title statistics { pages(sorting: TOP) { value count } } } }') || { echo "the permanent token works no more" >&2; exit 1; }
  echo "$sites" | jq -e 'any(.domains[]; .title == "kept.example.com" and any(.statistics.pages[]; .value == "https://kept.example.com/kept" and .count == 1))' >/dev/null ||
    { echo "the website or its visit is gone: $sites" >&2; exit 1; }
  ;;
esac
