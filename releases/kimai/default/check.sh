#!/bin/sh
# An hour of work for a customer, the invoice made of it and a document uploaded to make other invoices, by the administrator.
set -eu
url=$2
password=$(docker exec "$3-kimai-1" printenv ADMINPASS)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 90 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" -H "X-Requested-With: Kimai" "$url/$path" "$@"
}
json() {
  path=$1
  shift
  web "api/$path" -H "Content-Type: application/json" "$@"
}
token() { web "$1" | grep -o "<input[^>]*name=\"[^\"]*$2[^\"]*\"[^>]*>" | grep -o ' value="[^"]*"' | head -n 1 | cut -d '"' -f 2; }
web en/login_check -o /dev/null -d _username=admin --data-urlencode "_password=$password" --data-urlencode "_csrf_token=$(token en/login _csrf_token)"
json users/me | jq -e '.username == "admin"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  web en/wizard/intro -o /dev/null
  web en/wizard/profile -o /dev/null --data-urlencode "form[_token]=$(token en/wizard/profile _token)" -d "form[language]=en" -d "form[locale]=en" -d "form[timezone]=UTC" -d "form[skin]=default" -d "form[reload]=0"
  customer=$(json customers --data '{"name": "Kept customer", "country": "IT", "currency": "EUR", "timezone": "UTC", "visible": true}' | jq -re .id)
  project=$(json projects --data "{\"name\": \"Kept project\", \"customer\": $customer, \"visible\": true}" | jq -re .id)
  activity=$(json activities --data "{\"name\": \"Kept activity\", \"project\": $project, \"visible\": true}" | jq -re .id)
  json timesheets --data "{\"begin\": \"2026-01-05T10:00:00\", \"end\": \"2026-01-05T11:00:00\", \"project\": $project, \"activity\": $activity, \"description\": \"Kept work\", \"fixedRate\": 70}" >/dev/null
  python3 -c 'import sys, zipfile
part = "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"
kind = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"
with zipfile.ZipFile(sys.argv[1], "w") as file:
    file.writestr("[Content_Types].xml", "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"%s\"/></Types>" % part)
    file.writestr("_rels/.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"r1\" Type=\"%s\" Target=\"word/document.xml\"/></Relationships>" % kind)
    file.writestr("word/document.xml", "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body><w:p><w:r><w:t>Kept document</w:t></w:r></w:p></w:body></w:document>")' "$work/kept.docx"
  web en/invoice/document_upload -o /dev/null -F "invoice_document_upload_form[_token]=$(token en/invoice/document_upload _token)" \
    -F "invoice_document_upload_form[document]=@$work/kept.docx;type=application/vnd.openxmlformats-officedocument.wordprocessingml.document"
  web en/invoice/template/create -o "$work/page" --data-urlencode "invoice_template_form[_token]=$(token en/invoice/template/create _token)" -d "invoice_template_form[name]=Kept template" -d "invoice_template_form[title]=Kept title" \
    -d "invoice_template_form[dueDays]=30" -d "invoice_template_form[vat]=0" -d "invoice_template_form[renderer]=default" -d "invoice_template_form[calculator]=default" -d "invoice_template_form[numberGenerator]=default" \
    -d "invoice_template_form[language]=en" -d "invoice_template_form[customer]=$customer"
  docker exec -u www-data "$3-kimai-1" /opt/kimai/bin/console kimai:invoice:create --user=admin --customer="$customer" --template="Kept template" --start=2026-01-01 --end=2026-01-31 >"$work/invoice" 2>&1 || true
  # The command also ends well when it made no invoice.
  grep -q "Created 1 invoice" "$work/invoice" || { cat "$work/invoice" >&2; exit 1; }
  ;;
verify)
  json "timesheets?user=all&begin=2026-01-01T00:00:00&end=2026-01-31T00:00:00" | jq -e 'any(.[]; .description == "Kept work" and .duration == 3600)' >/dev/null || { echo "the hour of work is gone" >&2; exit 1; }
  invoice=$(json "invoices?begin=2026-01-01T00:00:00" | jq -re '.[] | select(.customer.name == "Kept customer") | .id') || { echo "the invoice is gone" >&2; exit 1; }
  web "api/invoices/$invoice/download" | head -c 5 | grep -q %PDF- || { echo "the invoice's file is gone" >&2; exit 1; }
  web en/invoice/document_download/kept -o "$work/kept.docx" || { echo "the uploaded document is gone" >&2; exit 1; }
  python3 -c 'import sys, zipfile
assert "Kept document" in zipfile.ZipFile(sys.argv[1]).read("word/document.xml").decode()' "$work/kept.docx" || { echo "the uploaded document is another one now" >&2; exit 1; }
  ;;
esac
