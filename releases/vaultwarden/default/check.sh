#!/bin/sh
# An account and a note in its vault, through the API the Bitwarden apps use.
set -eu
url=$2
email=keeper@example.com
# The apps encrypt before they send: the server only ever holds texts like these.
hash=S2VwdCBieSBEZXBsbyBrZXB0IGJ5IERlcGxvIGtlcHQ=
text='2.a2VwdGtlcHRrZXB0a2VwdA==|S2VwdCBieSBEZXBsbyBrZQ==|S2VwdCBieSBEZXBsbyBrZXB0IGJ5IERlcGxvIGtlcHQ='
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" "$url/$path" "$@"
}
# Every Bitwarden app sends its version, and from 1.38.0 a login without one is refused.
login() {
  token=$(api identity/connect/token -H "Bitwarden-Client-Version: 2026.10.1" --data-urlencode "username=$email" --data-urlencode "password=$hash" \
    -d grant_type=password -d "scope=api offline_access" -d client_id=web -d deviceType=9 -d deviceName=kept \
    -d deviceIdentifier=2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01 | jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  signup=$(api identity/accounts/register/send-verification-email -H "Content-Type: application/json" -H "Accept: application/json" \
    --data "{\"email\": \"$email\", \"name\": \"Keeper\"}" | jq -re .)
  api identity/accounts/register/finish -H "Content-Type: application/json" --data "{
    \"email\": \"$email\", \"emailVerificationToken\": \"$signup\", \"masterPasswordHash\": \"$hash\", \"masterPasswordHint\": null, \"key\": \"$text\",
    \"kdf\": 0, \"kdfIterations\": 600000, \"keys\": {\"publicKey\": \"$hash\", \"encryptedPrivateKey\": \"$text\"}
  }" >/dev/null
  login
  user=$(api api/accounts/profile | jq -re '.id // .Id')
  api api/ciphers -H "Content-Type: application/json" --data "{\"encryptedFor\": \"$user\", \"type\": 2, \"name\": \"$text\", \"notes\": \"$text\", \"secureNote\": {\"type\": 0}}" >/dev/null
  ;;
verify)
  login
  api api/sync | jq -e --arg text "$text" --arg email "$email" \
    '(.profile // .Profile).email == $email and any((.ciphers // .Ciphers)[]; .name == $text and .notes == $text)' >/dev/null ||
    { echo "the note is gone" >&2; exit 1; }
  ;;
esac
