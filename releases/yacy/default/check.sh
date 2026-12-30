#!/bin/sh
# A page in the search index, found again by a word of its text.
set -eu
password=$(docker exec "$3-yacy-1" printenv ADMIN_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 --anyauth -u "admin:$password" "$url/$path" "$@"
}
found() {
  curl -fsS -m 60 "$url/yacysearch.json?query=keptwordbydeplo&resource=local&verify=false" | jq -e 'any(.channels[].items[]; .link == "http://kept.example.com/kept.html")' >/dev/null
}
for _ in $(seq 60); do
  api Status.html -o /dev/null 2>/dev/null && break
  sleep 2
done
case $1 in
seed)
  page=$(mktemp)
  trap 'rm -f "$page"' EXIT
  echo '<html><head><title>Kept page</title></head><body><p>Kept text with the keptwordbydeplo in it.</p></body></html>' >"$page"
  answer=$(api api/push_p.json -F count=1 -F synchronous=true -F commit=true -F url-0=http://kept.example.com/kept.html -F collection-0=kept \
    -F "responseHeader-0=Last-Modified:Tue, 15 Nov 1994 12:45:26 GMT" -F responseHeader-0=Content-Type:text/html -F "data-0=@$page;type=text/html;filename=kept.html")
  for _ in $(seq 20); do
    found 2>/dev/null && exit
    sleep 2
  done
  echo "the page is not in the index: $answer $(curl -sS -m 30 "$url/yacysearch.json?query=keptwordbydeplo&resource=local&verify=false")" >&2
  exit 1
  ;;
verify)
  api Status.html -o /dev/null || { echo "the generated password is refused" >&2; exit 1; }
  for _ in $(seq 20); do
    found 2>/dev/null && exit
    sleep 2
  done
  echo "the page is gone from the index" >&2
  exit 1
  ;;
esac
