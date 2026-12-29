#!/bin/sh
# The first administrator, a user with a file stored encrypted under a key of their own, and a password-protected share.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/api/v2/$path" "$@"
}
login() {
  curl -fsS -m 30 -u "$2:Kept-by-Deplo-2026" "$url/api/v2/$1" | jq -re .access_token || { echo "$2 cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  form=$(curl -fsS -m 30 -c "$jar" "$url/web/admin/setup" | sed -n 's/.*name="_form_token" value="\([^"]*\)".*/\1/p' | head -n 1)
  curl -fsS -m 30 -o /dev/null -b "$jar" "$url/web/admin/setup" --data-urlencode "_form_token=$form" -d username=keeper \
    -d password=Kept-by-Deplo-2026 -d confirm_password=Kept-by-Deplo-2026
  token=$(login token keeper)
  # The file on disk only opens with this passphrase, which the app keeps as a secret.
  api users -H "Content-Type: application/json" --data '{"username": "reader", "password": "Kept-by-Deplo-2026", "status": 1, "permissions": {"/": ["*"]},
    "filesystem": {"provider": 4, "cryptconfig": {"passphrase": {"status": "Plain", "payload": "vJ7m2Qx9Lr4Tz8Wc1Bn6Yk3Hf5Dg0PsAeUiKeptOyNw="}}}}' >/dev/null
  token=$(login user/token reader)
  api "user/files/upload?path=kept.txt" -H "Content-Type: application/octet-stream" --data-binary "Kept file"
  api user/shares -H "Content-Type: application/json" --data '{"name": "Kept share", "scope": 1, "paths": ["/kept.txt"], "password": "Kept-by-Deplo-2026"}' >/dev/null
  ;;
verify)
  token=$(login token keeper)
  api users/reader | jq -e '.filesystem.provider == 4 and .filesystem.cryptconfig.passphrase.status != "Plain"' >/dev/null || { echo "the user is gone" >&2; exit 1; }
  ! docker exec "$3-sftpgo-1" grep -qr "Kept file" /srv/sftpgo/data || { echo "the file is not encrypted" >&2; exit 1; }
  token=$(login user/token reader)
  [ "$(api "user/files?path=kept.txt")" = "Kept file" ] || { echo "the file is gone or does not open" >&2; exit 1; }
  share=$(api user/shares | jq -re '.[] | select(.name == "Kept share") | .id') || { echo "the share is gone" >&2; exit 1; }
  [ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/api/v2/shares/$share")" = 401 ] || { echo "the share asks for no password" >&2; exit 1; }
  curl -fsS -m 30 -o /dev/null -u reader:Kept-by-Deplo-2026 "$url/api/v2/shares/$share" || { echo "the share lost its password" >&2; exit 1; }
  ;;
esac
