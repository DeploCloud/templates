#!/bin/sh
# A saved rule that holds the fingerprint of the certificate authority a user's devices trust, both seen at work through the proxy.
set -eu
[ "$1" != inputs ] || { echo "MITM_UPSTREAM=http://127.0.0.1:8081"; exit; }
url=$2
box=$3-mitmproxy-1
password=$(docker exec "$box" sh -c 'tr "\0" "\n" </proc/1/cmdline' | sed -n 's/^web_password=//p')
run() {
  curl -fsS -m 30 -H "Authorization: Bearer $password" -H "Content-Type: application/json" -b _mitmproxy_xsrf=6b657074 -H "X-XSRFToken: 6b657074" "$url/$1" -X "$2" --data "$3"
}
ca=$(mktemp)
trap 'rm -f "$ca"' EXIT
docker exec "$box" cat /home/mitmproxy/.mitmproxy/mitmproxy-ca-cert.pem >"$ca"
print=$(openssl x509 -in "$ca" -noout -fingerprint -sha256 | sed 's/.*=//')
case $1 in
seed)
  run options PUT "{\"modify_headers\": [\"|~s|X-Kept|$print\"]}"
  run commands/options.save POST '{"arguments": ["~/.mitmproxy/config.yaml"]}' | jq -e 'has("value")' >/dev/null || { echo "the options were not saved" >&2; exit 1; }
  ;;
verify)
  address=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$box")
  kept=$(curl -sS -m 30 -o /dev/null -w '%header{x-kept}' --cacert "$ca" --resolve "kept.example.com:8080:$address" https://kept.example.com:8080/)
  [ "$kept" = "$print" ] || { echo "the rule or the certificate authority is gone" >&2; exit 1; }
  ;;
esac
