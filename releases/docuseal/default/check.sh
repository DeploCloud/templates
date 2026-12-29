#!/bin/sh
# The first setup, then a contract filled in and signed with the account's own certificate.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app() {
  path=$1
  shift
  curl -fsS -m 90 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "X-Auth-Token: ${token:-}" "$url/$path" "$@"
}
# Every form of the page carries a token of its own.
form() {
  path=$1
  shift
  csrf=$(app "$path" | grep -o 'name="csrf-token" content="[^"]*"' | cut -d '"' -f 4)
  app "$@" --data-urlencode "authenticity_token=$csrf"
}
login() {
  form sign_in sign_in -o /dev/null --data-urlencode "user[email]=keeper@example.com" --data-urlencode "user[password]=Kept-by-Deplo-2026" || { echo "cannot log in" >&2; exit 1; }
}
reveal() {
  token=$(form settings/api settings/reveal_access_token -H "Accept: text/vnd.turbo-stream.html" --data-urlencode "password=Kept-by-Deplo-2026" | grep -o 'value="[^"]*"' | head -n 1 | cut -d '"' -f 2)
  [ -n "$token" ] || { echo "no API key" >&2; exit 1; }
}
case $1 in
seed)
  form setup setup -o /dev/null -d "user[first_name]=Keeper" -d "user[last_name]=Kept" -d "user[email]=keeper@example.com" -d "user[password]=Kept-by-Deplo-2026" \
    -d "account[name]=Kept company" -d "account[timezone]=UTC" -d "account[locale]=en-US" --data-urlencode "encrypted_config[value]=https://app.example.com"
  python3 - "$work/kept.pdf" <<'PY'
import sys
text = b"BT /F 12 Tf 20 150 Td (Kept contract) Tj ET"
objects = [
    b"<</Type/Catalog/Pages 2 0 R/AcroForm<</Fields[4 0 R]/DA(/F 12 Tf 0 g)/DR<</Font<</F 5 0 R>>>>>>>>",
    b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
    b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 200]/Resources<</Font<</F 5 0 R>>>>/Contents 6 0 R/Annots[4 0 R]>>",
    b"<</Type/Annot/Subtype/Widget/FT/Tx/T(Name)/Rect[20 100 200 120]/P 3 0 R/DA(/F 12 Tf 0 g)/F 4>>",
    b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>",
    b"<</Length %d>>stream\n%s\nendstream" % (len(text), text),
]
pdf, places = b"%PDF-1.7\n", []
for number, body in enumerate(objects, 1):
    places.append(len(pdf))
    pdf += b"%d 0 obj\n%s\nendobj\n" % (number, body)
start = len(pdf)
pdf += b"xref\n0 7\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % place for place in places)
pdf += b"trailer<</Size 7/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % start
open(sys.argv[1], "wb").write(pdf)
PY
  csrf=$(app "" | grep -o 'name="csrf-token" content="[^"]*"' | cut -d '"' -f 4)
  app templates_upload -o /dev/null -F "authenticity_token=$csrf" -F "files[]=@$work/kept.pdf;type=application/pdf"
  reveal
  template=$(app api/templates | jq -re '.data[] | select(.name == "kept") | "\"template_id\": \(.id), \"submitters\": [{\"role\": \"\(.submitters[0].name)\""')
  app api/submissions -H "Content-Type: application/json" -o /dev/null \
    --data "{\"send_email\": false, $template, \"email\": \"keeper@example.com\", \"completed\": true, \"values\": {\"Name\": \"Keeper\"}}]}"
  ;;
verify)
  login
  reveal
  id=$(app api/submissions | jq -re '.data[] | select(.template.name == "kept" and .status == "completed") | .id') || { echo "the contract is gone" >&2; exit 1; }
  signed=$(app "api/submissions/$id")
  echo "$signed" | jq -e 'any(.submitters[].values[]; .field == "Name" and .value == "Keeper")' >/dev/null || { echo "its answers are gone" >&2; exit 1; }
  file=$(echo "$signed" | jq -re '.documents[0].url')
  app "${file#*://*/}" -o "$work/signed.pdf" || { echo "its file is gone" >&2; exit 1; }
  printf '{"file": "%s"}' "$(base64 -w 0 "$work/signed.pdf")" >"$work/body"
  checked=$(app api/tools/verify -H "Content-Type: application/json" --data "@$work/body")
  echo "$checked" | jq -e '.checksum_status == "verified" and (.signatures | length > 0) and all(.signatures[].verification_result[]; .type != "error")' >/dev/null ||
    { echo "its signature is not good: $checked" >&2; exit 1; }
  ;;
esac
