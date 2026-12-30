#!/bin/sh
# A page, a PDF, a search alias and a rule, saved with the access token through the app's API.
set -eu
url=$2
token=$(docker exec "$3-nogon-1" printenv NOGON__APP__ACCESS_TOKEN 2>/dev/null) ||
  token=$(docker inspect "$3-nogon-1" | jq -r '.[0].Config.Env[]' | sed -n 's/^NOGON__APP__ACCESS_TOKEN=//p')
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "Origin: nogon://" -H "X-Access-Token: $token" "$url/api/$path" "$@"
}
for _ in $(seq 30); do
  api rules -o /dev/null 2>/dev/null && break
  sleep 2
done
case $1 in
seed)
  api add -o /dev/null -H 'Content-Type: application/json' \
    -d '{"url": "https://kept.example.com/page", "title": "Kept page", "text": "Kept words about a lighthouse", "html": "<title>Kept page</title><p>Kept words about a lighthouse</p>", "label": "keptlabel"}'
  pdf=$(python3 -c '
import base64
text = b"BT /F1 24 Tf 40 100 Td (Kept words in a document) Tj ET"
parts = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
         b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 200]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>",
         b"<</Length %d>>stream\n%s\nendstream" % (len(text), text), b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>"]
out, at = b"%PDF-1.4\n", []
for number, part in enumerate(parts, 1):
    at.append(len(out))
    out += b"%d 0 obj\n%s\nendobj\n" % (number, part)
start = len(out)
out += b"xref\n0 6\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % place for place in at)
out += b"trailer<</Size 6/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % start
print(base64.b64encode(out).decode())')
  api add_pdf -o /dev/null -H 'Content-Type: application/json' \
    -d "{\"document\": {\"url\": \"https://kept.example.com/file.pdf\", \"title\": \"Kept file\"}, \"pdf\": \"$pdf\"}"
  api add_alias -o /dev/null --data-urlencode "alias-keyword=keptalias" --data-urlencode "alias-value=lighthouse"
  api rules -o /dev/null --data-urlencode "skip=^https://unwanted\\.example\\.com/"
  ;;
verify)
  code=$(curl -s -m 60 -o /dev/null -w '%{http_code}' -H "Host: app.example.com" "$url/api/rules")
  [ "$code" = 403 ] || { echo "it answers without the access token: $code" >&2; exit 1; }
  api "document?url=https://kept.example.com/page" | jq -e '.title == "Kept page" and .label == "keptlabel" and (.html | contains("lighthouse"))' >/dev/null ||
    { echo "the page is gone" >&2; exit 1; }
  api "document?url=https://kept.example.com/file.pdf" | jq -e '.text | contains("Kept words in a document")' >/dev/null ||
    { echo "the PDF is gone" >&2; exit 1; }
  api rules | jq -e '.aliases.keptalias == "lighthouse" and (.skip | any(contains("unwanted")))' >/dev/null || { echo "the rules are gone" >&2; exit 1; }
  code=$(api add -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -d '{"url": "https://unwanted.example.com/", "title": "No", "text": "No"}' 2>/dev/null) || true
  [ "$code" = 406 ] || { echo "the rule does not refuse a page: $code" >&2; exit 1; }
  ;;
esac
