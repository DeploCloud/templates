#!/bin/sh
# The first account and a domain with its provider's secret, the way the app's own page saves them.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
app() {
  path=$1
  shift
  # Set up from a public address, it goes on answering there.
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Referer: https://app.example.com/login" "$url/$path" "$@"
}
login() {
  app loginFunc --data '{"Username": "keeper", "Password": "Kept-by-Deplo-2026"}' | jq -e '.Code == 200' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  login
  # A provider of one's own, which the page shows in full. It is off: nothing is sent.
  app save --data '{
    "Username": "keeper", "Password": "", "Lang": "en", "NotAllowWanAccess": false,
    "DnsConf": [{"Name": "Kept", "DnsName": "callback", "DnsID": "https://kept.example.com/update", "DnsSecret": "kept-secret", "Ipv4Enable": false, "Ipv4GetType": "url", "Ipv4Domains": "kept.example.com"}]
  }' | jq -e '.result == "ok"' >/dev/null || { echo "it does not save" >&2; exit 1; }
  ;;
verify)
  login
  # The page hands its settings to its script: version 6 as a text of JSON, version 7 as JSON.
  app "" | sed -n 's/^ *reloadConf(\("\[.*\]"\));$/\1/p; s/^ *window\.__DDNS_GO_BOOT__ = \(.*\);$/\1/p' |
    jq -e 'if type == "string" then fromjson else .dnsConf end | any(.[]; .DnsID == "https://kept.example.com/update" and .DnsSecret == "kept-secret" and .Ipv4Domains == "kept.example.com")' >/dev/null ||
    { echo "the domain and its secret are gone" >&2; exit 1; }
  ;;
esac
