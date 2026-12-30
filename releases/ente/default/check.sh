#!/bin/sh
# An account that signs in with the code sent to the inbox, and an album with an uploaded photo, through the app's own API.
# To the server every text is encrypted: it only ever holds texts like these.
set -eu
project=$3
address() { docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$project-$1-1"; }
api=http://$(address ente-museum):8080
files=http://$(address ente-minio):3200
inbox=http://$(address ente-mail):8025/mail/api/v1
password=$(docker exec "$3-ente-museum-1" printenv INBOX_PASSWORD)
work=$(mktemp -d)
trap 'docker rm -f "$project-kept-domain" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT
printf 'Kept photo' >"$work/file"
printf 'Kept small photo' >"$work/thumbnail"
ask() {
  path=$1
  shift
  curl -fsS -m 60 -H "X-Client-Package: io.ente.photos.web" -H "X-Auth-Token: ${token:-}" -H "Content-Type: application/json" "$api/$path" "$@"
}
bytes() { printf '%s' "Kept by Deplo, kept by Deplo, kept by Deplo, kept" | head -c "$1" | base64 -w 0; }
# The user's own key pair: with it only they can open the session the server gives them.
box() {
  python3 - "$@" <<'PY'
import base64, ctypes, ctypes.util, hashlib, sys
sodium = ctypes.CDLL(ctypes.util.find_library("sodium"))
secret, public = hashlib.sha256(b"Kept-by-Deplo-2026").digest(), ctypes.create_string_buffer(32)
sodium.crypto_scalarmult_base(public, secret)
if sys.argv[1] == "public":
    print(base64.b64encode(public.raw).decode())
else:
    sealed = base64.b64decode(sys.argv[2])
    opened = ctypes.create_string_buffer(len(sealed) - 48)
    assert sodium.crypto_box_seal_open(opened, sealed, ctypes.c_ulonglong(len(sealed)), public, secret) == 0
    print(base64.urlsafe_b64encode(opened.raw).decode())
PY
}
enter() {
  ask users/ott --data "{\"email\": \"keeper@example.com\", \"purpose\": \"$1\", \"client\": \"web\"}"
  for _ in $(seq 20); do
    code=$(curl -fsS -m 30 -u "admin:$password" "$inbox/messages" | jq -r '.messages[0] | "\(.Subject) \(.Snippet)"' | grep -oE '[0-9]{6}' | head -n 1) && [ -n "$code" ] && break
    sleep 1
  done
  ask users/verify-email --data "{\"email\": \"keeper@example.com\", \"ott\": \"$code\"}"
}
upload() {
  sum=$(openssl md5 -binary "$work/$1" | base64)
  target=$(ask files/upload-url --data "{\"contentLength\": $(wc -c <"$work/$1"), \"contentMD5\": \"$sum\"}")
  link=$(echo "$target" | jq -re .url)
  curl -fsS -m 60 -X PUT -H "Host: app.example.com" -H "Content-MD5: $sum" -H "Content-Type:" "$files/${link#https://*/}" --data-binary "@$work/$1" >&2
  echo "$target" | jq -re .objectKey
}
download() {
  link=$(ask "files/$1/v3/$2" | jq -re .url) || return 1
  curl -fsS -m 60 -H "Host: app.example.com" "$files/${link#https://*/}"
}
case $1 in
seed)
  token=$(enter signup | jq -re .token)
  ask users/attributes -X PUT --data "{\"keyAttributes\": {
    \"kekSalt\": \"$(bytes 16)\", \"encryptedKey\": \"$(bytes 48)\", \"keyDecryptionNonce\": \"$(bytes 24)\", \"memLimit\": 1073741824, \"opsLimit\": 4,
    \"publicKey\": \"$(box public)\", \"encryptedSecretKey\": \"$(bytes 48)\", \"secretKeyDecryptionNonce\": \"$(bytes 24)\",
    \"masterKeyEncryptedWithRecoveryKey\": \"$(bytes 48)\", \"masterKeyDecryptionNonce\": \"$(bytes 24)\",
    \"recoveryKeyEncryptedWithMasterKey\": \"$(bytes 48)\", \"recoveryKeyDecryptionNonce\": \"$(bytes 24)\"}}"
  # The server reads the photo back at the app's own address: this answers there as the domain does.
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=app.example.com -addext subjectAltName=DNS:app.example.com -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
  echo 'server { listen 443 ssl; ssl_certificate /etc/kept/cert.pem; ssl_certificate_key /etc/kept/key.pem; location / { proxy_pass http://ente-minio:3200; proxy_set_header Host $host; } }' >"$work/default.conf"
  chmod -R a+rX "$work"
  network=$(docker inspect -f '{{range $name, $_ := .NetworkSettings.Networks}}{{$name}}{{end}}' "$3-ente-minio-1")
  docker run -d --name "$3-kept-domain" --network "$network" --network-alias app.example.com -v "$work:/etc/kept:ro" \
    --entrypoint sh "$(docker inspect -f '{{.Config.Image}}' "$3-ente-web-1")" -c 'cp /etc/kept/default.conf /etc/nginx/conf.d/default.conf && exec nginx -g "daemon off;"' >/dev/null
  docker exec -i -u 0 "$3-ente-museum-1" sh -c 'cat >>/etc/ssl/certs/ca-certificates.crt' <"$work/cert.pem"
  album=$(ask collections --data "{\"encryptedKey\": \"$(bytes 48)\", \"keyDecryptionNonce\": \"$(bytes 24)\", \"encryptedName\": \"$(printf 'Kept album, kept by Deplo' | base64)\", \"nameDecryptionNonce\": \"$(bytes 24)\", \"type\": \"album\", \"attributes\": {\"version\": 1}}" | jq -re .collection.id)
  file=$(upload file)
  thumbnail=$(upload thumbnail)
  ask files --data "{\"collectionID\": $album, \"encryptedKey\": \"$(bytes 48)\", \"keyDecryptionNonce\": \"$(bytes 24)\",
    \"file\": {\"objectKey\": \"$file\", \"decryptionHeader\": \"$(bytes 24)\"}, \"thumbnail\": {\"objectKey\": \"$thumbnail\", \"decryptionHeader\": \"$(bytes 24)\"},
    \"metadata\": {\"encryptedData\": \"$(printf 'Kept title' | base64)\", \"decryptionHeader\": \"$(bytes 24)\"}}" >/dev/null
  ;;
verify)
  curl -fsS -m 30 "$2/" | grep -qi "<title[^>]*>ente" || { echo "the page is not the app's" >&2; exit 1; }
  token=$(enter login | jq -re .encryptedToken) || { echo "the account is gone" >&2; exit 1; }
  token=$(box open "$token")
  album=$(ask "collections/v2?sinceTime=0" | jq -re --arg name "$(printf 'Kept album, kept by Deplo' | base64)" '.collections[] | select(.encryptedName == $name) | .id') || { echo "the album is gone" >&2; exit 1; }
  photo=$(ask "collections/v2/diff?collectionID=$album&sinceTime=0" | jq -re --arg data "$(printf 'Kept title' | base64)" '.diff[] | select(.metadata.encryptedData == $data) | .id') || { echo "the photo is gone from the album" >&2; exit 1; }
  download download "$photo" | cmp -s - "$work/file" || { echo "the photo lost its content" >&2; exit 1; }
  download thumbnail "$photo" | cmp -s - "$work/thumbnail" || { echo "the small photo lost its content" >&2; exit 1; }
  ;;
esac
