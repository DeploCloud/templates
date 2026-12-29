#!/bin/sh
# A published package, which holds the token of an npm login. Publishing asks registry.npmjs.org if the name is free.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/$path" "$@"
}
# What npm login sends.
password=$(docker exec "$3-verdaccio-1" printenv ADMIN_PASSWORD)
token=$(curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" -X PUT "$url/-/user/org.couchdb.user:admin" \
  --data "{\"name\": \"admin\", \"password\": \"$password\"}" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  mkdir "$work/package"
  echo '{"name": "@kept/package", "version": "1.0.0"}' >"$work/package/package.json"
  echo "$token" >"$work/package/token"
  tar czf "$work/kept.tgz" -C "$work" package
  base64 -w 0 "$work/kept.tgz" >"$work/kept.b64"
  jq -n --rawfile data "$work/kept.b64" --arg sum "$(sha1sum "$work/kept.tgz" | cut -d ' ' -f 1)" --argjson size "$(wc -c <"$work/kept.tgz")" '{
    _id: "@kept/package", name: "@kept/package", description: "Kept text", "dist-tags": {latest: "1.0.0"},
    versions: {"1.0.0": {name: "@kept/package", version: "1.0.0", description: "Kept text", readme: "Kept text",
      dist: {shasum: $sum, tarball: "https://app.example.com/@kept/package/-/package-1.0.0.tgz"}}},
    _attachments: {"@kept/package-1.0.0.tgz": {content_type: "application/octet-stream", data: $data, length: $size}}
  }' | api @kept%2fpackage -X PUT --data @- >/dev/null
  ;;
verify)
  api @kept%2fpackage >"$work/kept.json" || { echo "the package is gone" >&2; exit 1; }
  jq -e '."dist-tags".latest == "1.0.0" and .versions."1.0.0".description == "Kept text"' "$work/kept.json" >/dev/null || { echo "its version is gone" >&2; exit 1; }
  file=$(jq -r '.versions."1.0.0".dist.tarball' "$work/kept.json")
  api "${file#*://*/}" >"$work/kept.tgz" || { echo "its file is gone" >&2; exit 1; }
  [ "$(sha1sum "$work/kept.tgz" | cut -d ' ' -f 1)" = "$(jq -r '.versions."1.0.0".dist.shasum' "$work/kept.json")" ] || { echo "its file changed" >&2; exit 1; }
  token=$(tar xzf "$work/kept.tgz" -O package/token)
  api -/whoami | jq -e '.username == "admin"' >/dev/null || { echo "the earlier npm login no longer works" >&2; exit 1; }
  ;;
esac
