#!/bin/sh
# A domain of its own, a blocked name, a transfer key and a token, through the app's own API and its secure DNS.
set -eu
password=$(docker exec "$3-dns-server-1" printenv DNS_SERVER_ADMIN_PASSWORD)
url=$2
dns=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-dns-server-1")/dns-query
api() {
  path=$1
  shift
  answer=$(curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@")
  echo "$answer" | jq -ce 'select(.status == "ok")' || { echo "$path: $answer" >&2; return 1; }
}
login() { token=$(api user/login -d user=admin --data-urlencode "pass=$password" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }; }
# A device asks for the text of token.kept.example.
ask() { curl -fsS -m 30 -H "Accept: application/dns-message" "$dns?dns=$(printf '\0\0\1\0\0\1\0\0\0\0\0\0\5token\4kept\7example\0\0\20\0\1' | base64 -w 0 | tr '+/' '-_' | tr -d '=')"; }
case $1 in
seed)
  login
  # Only this answer shows the token: the domain keeps it.
  kept=$(api user/createToken -d user=admin --data-urlencode "pass=$password" -d tokenName=kept | jq -re .token)
  api zones/create -d zone=kept.example -d type=Primary >/dev/null
  api zones/records/add -d domain=token.kept.example -d zone=kept.example -d type=TXT -d "text=$kept" >/dev/null
  api blocked/add -d domain=ads.example >/dev/null
  api settings/set -d "tsigKeys=kept|S2VwdCBieSBEZXBsbw==|hmac-sha256" >/dev/null
  ;;
verify)
  login
  token=$(ask | grep -ao '[0-9a-f]\{64\}') || { echo "the domain is gone" >&2; exit 1; }
  api settings/get | jq -e 'any(.response.tsigKeys[]?; .keyName == "kept" and .sharedSecret == "S2VwdCBieSBEZXBsbw==")' >/dev/null || { echo "the token does not work, or the transfer key is gone" >&2; exit 1; }
  api "blocked/list?domain=ads.example" | jq -e '.response.records | length > 0' >/dev/null || { echo "the name is no longer blocked" >&2; exit 1; }
  for log in $(api logs/list | jq -r '.response.logFiles[].fileName'); do
    curl -fsS -m 30 -H "Authorization: Bearer $token" "$url/api/logs/download?fileName=$log" | grep -q "kept.example" && exit
  done
  echo "the log is gone" >&2
  exit 1
  ;;
esac
