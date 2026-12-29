#!/bin/sh
# A document its owner signed and the app sealed, by a user who confirms the address with the link sent by mail,
# through the app's own API. The mail server is this script, in the app's container.
set -eu
[ "$1" != inputs ] || { printf 'SMTP_HOST=127.0.0.1\nSMTP_USERNAME=keeper@example.com\nSMTP_PASSWORD=Kept-by-Deplo-2026\n'; exit; }
url=$2
box=$3-documenso-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
: >"$work/cookies"
web() {
  path=$1
  shift
  # The app's cookies are for its https address, so curl's own jar refuses them here.
  curl -fsS -m 60 -D "$work/headers" -H "Cookie: $(cat "$work/cookies")" -H "Origin: https://app.example.com" -H "Content-Type: application/json" "$url/api/$path" "$@" || return
  sed -n 's/^set-cookie: \([^;]*;\).*/\1/Ip' "$work/headers" | tr -d '\n' >>"$work/cookies"
}
rpc() { jq -n --argjson input "$2" '{json: $input}' | web "trpc/$1" --data-binary @- | jq -ce .result.data.json; }
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: $token" "$url/api/v2/$path" "$@"
}
login() {
  csrf=$(web auth/csrf | jq -re .csrfToken)
  web auth/email-password/authorize --data "{\"email\": \"keeper@example.com\", \"password\": \"Kept-by-Deplo-2026\", \"csrfToken\": \"$csrf\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
  team=$(web trpc/organisation.internal.getOrganisationSession | jq -re '.result.data.json[0].teams[0].id')
  token=$(rpc apiToken.create "{\"teamId\": $team, \"tokenName\": \"kept\", \"expirationDate\": null}" | jq -re .token)
}
case $1 in
seed)
  docker exec -i "$box" node - <<'JS'
const net = require("node:net");
const post = async (path, body) => {
  const answer = await fetch(`http://127.0.0.1:3000/api/auth/email-password/${path}`, {
    method: "POST",
    headers: {"content-type": "application/json", origin: "https://app.example.com"},
    body: JSON.stringify(body),
  });
  if (!answer.ok) throw new Error(`${path}: ${answer.status} ${await answer.text()}`);
};
const fail = (error) => { console.error(error); process.exit(1); };
setTimeout(() => fail("no mail came"), 120000);
net.createServer((mail) => {
  let text = "", inside = false;
  mail.on("error", () => {});
  mail.write("220 kept\r\n");
  mail.on("data", (data) => {
    text += data;
    if (inside) {
      const link = text.replace(/=\r\n/g, "").match(/verify-email\/([\w-]+)/);
      if (!text.endsWith("\r\n.\r\n")) return;
      mail.write("250 ok\r\n");
      if (!link) return fail(`no link in the mail: ${text}`);
      return post("verify-email", {token: link[1]}).then(() => process.exit(0), fail);
    }
    if (!text.endsWith("\r\n")) return;
    if (text.startsWith("EHLO")) mail.write("250-kept\r\n250 AUTH PLAIN\r\n");
    else if (text.startsWith("AUTH")) mail.write("235 ok\r\n");
    else if (text.startsWith("DATA")) { inside = true; mail.write("354 go\r\n"); }
    else mail.write("250 ok\r\n");
    text = "";
  });
}).listen(587, "127.0.0.1", () => post("signup", {name: "Keeper", email: "keeper@example.com", password: "Kept-by-Deplo-2026"}).catch(fail));
JS
  login
  python3 - "$work/kept.pdf" <<'PY'
import sys
text = b"BT /F1 24 Tf 72 700 Td (Kept text) Tj ET"
parts = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
         b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
         b"<< /Length %d >>\nstream\n%s\nendstream" % (len(text), text),
         b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
pdf, at = b"%PDF-1.7\n", []
for number, part in enumerate(parts, 1):
    at.append(len(pdf))
    pdf += b"%d 0 obj\n%s\nendobj\n" % (number, part)
start = len(pdf)
pdf += b"xref\n0 6\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % place for place in at)
pdf += b"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % start
open(sys.argv[1], "wb").write(pdf)
PY
  envelope=$(api envelope/create -F "files=@$work/kept.pdf;type=application/pdf" -F 'payload={
    "title": "Kept document", "type": "DOCUMENT",
    "recipients": [{"email": "keeper@example.com", "name": "Keeper", "role": "SIGNER", "fields": [
      {"type": "SIGNATURE", "page": 1, "positionX": 10, "positionY": 70, "width": 30, "height": 5}
    ]}]
  }' | jq -re .id)
  signer=$(api envelope/distribute -H "Content-Type: application/json" --data "{\"envelopeId\": \"$envelope\", \"meta\": {\"distributionMethod\": \"NONE\"}}" | jq -re '.recipients[0].token')
  api "envelope/$envelope" >"$work/envelope"
  rpc envelope.field.sign "{\"token\": \"$signer\", \"fieldId\": $(jq -re '.fields[0].id' "$work/envelope"), \"fieldValue\": {\"type\": \"SIGNATURE\", \"value\": \"Keeper\"}}" >/dev/null
  rpc recipient.completeDocumentWithToken "{\"token\": \"$signer\", \"documentId\": $(jq -re '.secondaryId | ltrimstr("document_")' "$work/envelope")}" >/dev/null
  for _ in $(seq 60); do
    status=$(api "envelope/$envelope" | jq -r .status)
    [ "$status" != COMPLETED ] || break
    sleep 2
  done
  [ "$status" = COMPLETED ] || { echo "the document is not sealed: $status" >&2; exit 1; }
  ;;
verify)
  login
  envelope=$(api envelope | jq -re '.data[] | select(.title == "Kept document" and .status == "COMPLETED") | .id') || { echo "the signed document is gone" >&2; exit 1; }
  item=$(api "envelope/$envelope" | jq -re '.envelopeItems[0].id')
  api "envelope/item/$item/download?version=signed" -o "$work/signed.pdf" || { echo "its file is gone" >&2; exit 1; }
  grep -aq "^%PDF" "$work/signed.pdf" && grep -aq "/ByteRange" "$work/signed.pdf" || { echo "its file lost the seal" >&2; exit 1; }
  ;;
esac
