#!/bin/sh
# A site with its owner, a published post and an uploaded picture, through the app's own API. Its passwords allow no hyphen.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Accept: application/json" "$url/$path" "$@"
}
login() {
  page=$(curl -fsS -m 30 -b "$jar" -c "$jar" "$url/login")
  csrf=$(printf '%s\n' "$page" | grep -o '<input[^>]*name="_csrf"[^>]*>' | grep -o 'value="[^"]*"' | head -n 1 | cut -d '"' -f 2)
  pem=$(mktemp)
  { echo "-----BEGIN PUBLIC KEY-----"; printf '%s\n' "$page" | grep -o 'publicKey = "[^"]*"' | cut -d ' ' -f 3 | jq -r . | fold -w 64; echo "-----END PUBLIC KEY-----"; } >"$pem"
  password=$(printf Kept.by.Deplo.2026 | openssl pkeyutl -encrypt -pubin -inkey "$pem" | base64 -w 0)
  rm -f "$pem"
  api login -o /dev/null --data-urlencode "_csrf=$csrf" --data-urlencode username=keeper --data-urlencode "password=$password"
  api apis/api.console.halo.run/v1alpha1/users/- | jq -e '.user.metadata.name == "keeper"' >/dev/null 2>&1 || { echo "cannot log in" >&2; exit 1; }
}
picture=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
case $1 in
seed)
  api system/setup --data-urlencode language=en --data-urlencode externalUrl=https://app.example.com --data-urlencode "siteTitle=Kept site" \
    --data-urlencode username=keeper --data-urlencode email=keeper@example.com --data-urlencode password=Kept.by.Deplo.2026
  login
  api apis/api.console.halo.run/v1alpha1/posts -H "Content-Type: application/json" --data '{
    "post": {"apiVersion": "content.halo.run/v1alpha1", "kind": "Post", "metadata": {"name": "kept-post"}, "spec": {
      "title": "Kept post", "slug": "kept-post", "deleted": false, "publish": false, "pinned": false, "allowComment": true, "visible": "PUBLIC", "priority": 0,
      "excerpt": {"autoGenerate": true, "raw": ""}, "categories": [], "tags": [], "htmlMetas": []}},
    "content": {"raw": "<p>Kept text</p>", "content": "<p>Kept text</p>", "rawType": "HTML"}
  }' >/dev/null
  api apis/api.console.halo.run/v1alpha1/posts/kept-post/publish -X PUT >/dev/null
  echo "$picture" | base64 -d | api apis/api.console.halo.run/v1alpha1/attachments/upload -F policyName=default-policy -F "file=@-;filename=kept.png;type=image/png" >/dev/null
  ;;
verify)
  login
  api apis/api.console.halo.run/v1alpha1/posts/kept-post/head-content | jq -e '.content | contains("Kept text")' >/dev/null || { echo "the post is gone" >&2; exit 1; }
  file=$(api apis/api.console.halo.run/v1alpha1/attachments | jq -re '.items[] | select(.spec.displayName | startswith("kept")) | .status.permalink') || { echo "the attachment is gone" >&2; exit 1; }
  [ "$(api "upload/${file#*/upload/}" | base64 -w 0)" = "$picture" ] || { echo "its file is gone: $file" >&2; exit 1; }
  ;;
esac
