#!/bin/sh
# A user with an access key made in the admin page, and a file stored with that key through the S3 API.
set -eu
url=$2
box=$3-seaweedfs-1
s3=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$box"):8333
password=$(docker exec "$box" printenv WEED_ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
admin() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "X-CSRF-Token: ${csrf:-}" "$url/$path" "$@"
}
store() {
  path=$1
  shift
  curl -fsS -m 60 --aws-sigv4 "aws:amz:us-east-1:s3" --user "KEPTBYDEPLO202600001:Kept-by-Deplo-2026-kept-by-deplo-2026-kep" "$s3/$path" "$@"
}
csrf=$(admin login | sed -n 's/.*name="csrf_token" value="\([^"]*\)".*/\1/p' | head -n 1)
admin login -o /dev/null -d username=admin --data-urlencode "password=$password" --data-urlencode "csrf_token=$csrf"
csrf=$(admin admin | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p' | head -n 1)
[ -n "$csrf" ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  admin api/users -H "Content-Type: application/json" --data '{"username": "keeper", "email": "keeper@example.com", "actions": ["Admin"]}' >/dev/null
  admin api/users/keeper/access-keys -H "Content-Type: application/json" \
    --data '{"access_key": "KEPTBYDEPLO202600001", "secret_key": "Kept-by-Deplo-2026-kept-by-deplo-2026-kep"}' >/dev/null
  # The S3 side learns of the new key a moment later.
  for _ in $(seq 30); do
    store kept -X PUT 2>/dev/null && break
    sleep 1
  done
  store kept/kept.txt -X PUT -H "Content-Type: text/plain" --data-binary "Kept file"
  ;;
verify)
  admin api/users | jq -e 'any(.users[]; .username == "keeper" and .email == "keeper@example.com")' >/dev/null || { echo "the user is gone" >&2; exit 1; }
  [ "$(store kept/kept.txt)" = "Kept file" ] || { echo "the file or its access key is gone" >&2; exit 1; }
  ;;
esac
