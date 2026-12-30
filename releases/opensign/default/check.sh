#!/bin/sh
# The first administrator, a PDF they uploaded and signed, and a contact; a second PDF is signed with the same certificate.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
session=
parse() {
  path=$1
  shift
  curl --fail-with-body -sS -m 90 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "X-Parse-Application-Id: opensign" -H 'Content-Type: application/json' \
    ${session:+-H "X-Parse-Session-Token: $session"} "$url/api/app/$path" "$@"
}
call() {
  name=$1
  answer=$(parse "functions/$name" -d "$2") || { echo "$name: $answer" >&2; return 1; }
  echo "$answer" | jq -e .result
}
for _ in $(seq 60); do
  parse health -o /dev/null 2>/dev/null && break
  sleep 2
done
# It answers before its migrations end, and prints this line when they do.
for _ in $(seq 60); do
  docker logs "$3-opensign-server-1" 2>&1 | grep -q '^Command output: ' && migrated=1 && break
  sleep 2
done
[ -n "${migrated:-}" ] || { echo "its migrations do not end" >&2; exit 1; }
# The app takes only its own signed links, on its own domain.
fetch() { curl -fsS -m 60 -H "Host: app.example.com" "$url${1#https://app.example.com}"; }
pdf() {
  python3 -c '
import base64
parts = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>", b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 200]>>"]
out, at = b"%PDF-1.4\n", []
for number, part in enumerate(parts, 1):
    at.append(len(out))
    out += b"%d 0 obj\n%s\nendobj\n" % (number, part)
start = len(out)
out += b"xref\n0 4\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % place for place in at)
out += b"trailer<</Size 4/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % start
print(base64.b64encode(out).decode())'
}
# sign <name>: uploads a PDF, makes a document of it and signs it; prints its id.
sign() {
  user=$(call getUserDetails '{}')
  file=$(pdf | base64 -d | curl -fsS -m 60 -H "Host: app.example.com" -H "X-Parse-Application-Id: opensign" -H "X-Parse-Session-Token: $session" -H 'Content-Type: application/pdf' --data-binary @- "$url/api/app/files/kept.pdf" | jq -re .url)
  id=$(parse classes/contracts_Document -d "$(echo "$user" | jq -c --arg name "$1" --arg file "${file%%\?*}" '{Name: $name, Note: "Kept note", URL: $file, IsSendMail: false, Signers: [],
    ExtUserPtr: {__type: "Pointer", className: "contracts_Users", objectId: .objectId}, CreatedBy: {__type: "Pointer", className: "_User", objectId: .UserId.objectId}}')" | jq -re .objectId)
  call signPdf "{\"docId\": \"$id\", \"pdfFile\": \"$(pdf)\", \"signature\": \"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==\"}" >/dev/null
  echo "$id"
}
# signer <document id>: the certificate a signed PDF carries.
signer() {
  link=$(call getDocument "{\"docId\": \"$1\"}" | jq -re 'select(.IsCompleted) | .SignedUrl') || return 1
  fetch "$link" >"$work/signed.pdf"
  python3 -c '
import re, sys
found = re.search(rb"/Contents\s*<([0-9a-fA-F]+)>", open(sys.argv[1], "rb").read())
sys.stdout.buffer.write(bytes.fromhex(found[1].decode()))' "$work/signed.pdf" | openssl pkcs7 -inform DER -print_certs 2>/dev/null | openssl x509 -noout -fingerprint -sha256
}
login() { session=$(call loginuser '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .sessionToken); }
case $1 in
seed)
  call addadmin '{"userDetails": {"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "company": "Kept company", "jobTitle": "Keeper", "phone": "", "timezone": "UTC"}}' >/dev/null
  login
  call savecontact '{"name": "Kept contact", "email": "contact@example.com", "phone": ""}' >/dev/null
  id=$(sign "Kept contract")
  signer "$id" >/dev/null || { echo "the document is not signed: $(call getDocument "{\"docId\": \"$id\"}")" >&2; exit 1; }
  ;;
verify)
  login || { echo "cannot sign in" >&2; exit 1; }
  id=$(parse 'classes/contracts_Document' -G --data-urlencode 'where={"Name": "Kept contract"}' | jq -re '.results[0].objectId') || { echo "the document is gone" >&2; exit 1; }
  old=$(signer "$id") && [ -n "$old" ] || { echo "the signed PDF is gone" >&2; exit 1; }
  parse 'classes/contracts_Contactbook' | jq -e '.results | any(.Name == "Kept contact")' >/dev/null || { echo "the contact is gone" >&2; exit 1; }
  new=$(signer "$(sign "Kept again")")
  [ "$old" = "$new" ] || { echo "it signs with another certificate: $old, $new" >&2; exit 1; }
  ;;
esac
