#!/bin/sh
# A device, a blocked name and the log of that device asking for it, through the app's own API and its secure DNS.
set -eu
url=$2
password=$(docker exec "$3-adguard-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/control/$path" "$@"
}
api status >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api clients/add --data '{"name": "Kept phone", "ids": ["kept-phone"], "use_global_settings": true, "use_global_blocked_services": true, "tags": [], "upstreams": []}'
  api filtering/set_rules --data '{"rules": ["||kept.example^"]}'
  # The phone asks for ads.kept.example.
  query=$(printf '\0\0\1\0\0\1\0\0\0\0\0\0\3ads\4kept\7example\0\0\1\0\1' | base64 | tr '+/' '-_' | tr -d '=')
  curl -fsS -m 30 -o /dev/null -H "Accept: application/dns-message" "$url/dns-query/kept-phone?dns=$query"
  ;;
verify)
  api clients | jq -e 'any(.clients[]?; .name == "Kept phone" and .ids == ["kept-phone"])' >/dev/null || { echo "the device is gone" >&2; exit 1; }
  api "filtering/check_host?name=ads.kept.example" | jq -e '.reason == "FilteredBlackList"' >/dev/null || { echo "the name is no longer blocked" >&2; exit 1; }
  api "querylog?search=ads.kept.example" | jq -e 'any(.data[]; .client_id == "kept-phone" and .question.name == "ads.kept.example" and .reason == "FilteredBlackList")' >/dev/null ||
    { echo "the query log is gone: $(api querylog)" >&2; exit 1; }
  ;;
esac
