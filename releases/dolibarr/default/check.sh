#!/bin/sh
# Two modules switched on, an API key, a company and a file on it: the key through the pages of the administrator, the rest through the API.
set -eu
url=$2
password=$(docker exec "$3-dolibarr-1" printenv DOLI_ADMIN_PASSWORD)
jar=$(mktemp)
form=$(mktemp)
trap 'rm -f "$jar" "$form"' EXIT
web() {
  path=$1
  shift
  curl -fsSL -m 90 -b "$jar" -c "$jar" --connect-to "app.example.com:80:${url#http://}" "http://app.example.com/$path" "$@"
}
token() { grep -o 'name="token" value="[^"]*"' | head -n 1 | sed 's/.*value="//; s/"$//'; }
login() {
  : >"$jar"
  key=$(web index.php | token)
  web index.php --data-urlencode "token=$key" -d actionlogin=login -d loginfunction=loginfunction -d username=admin --data-urlencode "password=$1" | grep -q 'user/logout.php'
}
api() {
  path=$1
  shift
  curl -fsS -m 90 -H "Host: app.example.com" -H "DOLAPIKEY: Kept-by-Deplo-2026" -H 'Content-Type: application/json' "$url/api/index.php/$path" "$@"
}
for _ in $(seq 60); do
  web index.php 2>/dev/null | grep -q actionlogin && break
  sleep 3
done
case $1 in
seed)
  login "$password" || { echo "cannot sign in" >&2; exit 1; }
  for module in modSociete modApi; do
    key=$(web admin/modules.php | token)
    web "admin/modules.php?mode=commonkanban&action=set&token=$key&value=$module" -o /dev/null
  done
  # The page sends all its fields back as they are, with the key.
  web 'user/card.php?id=1&action=edit' >"$form"
  python3 -c '
import sys, urllib.parse
from html.parser import HTMLParser
class Form(HTMLParser):
    fields, select = {}, None
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "input" and a.get("name") and (a.get("type") not in ("checkbox", "radio", "file", "submit", "button") or "checked" in a): self.fields[a["name"]] = a.get("value") or ""
        if tag == "select": self.select = a.get("name")
        if tag == "option" and self.select and "selected" in a: self.fields[self.select] = a.get("value") or ""
form = Form()
form.feed(open(sys.argv[1]).read())
form.fields.update(action="update", id="1", api_key="Kept-by-Deplo-2026", save="Save")
form.fields.pop("cancel", None)
print(urllib.parse.urlencode(form.fields), end="")' "$form" >"$form.data"
  web 'user/card.php?id=1' -o /dev/null -d @"$form.data"
  rm -f "$form.data"
  id=$(api thirdparties -d '{"name": "Kept company", "client": 1, "code_client": "auto", "email": "keeper@example.com"}')
  api documents/upload -o /dev/null -d "{\"filename\": \"kept.txt\", \"modulepart\": \"societe\", \"ref\": \"$id\", \"filecontent\": \"$(printf 'Kept file' | base64)\", \"fileencoding\": \"base64\"}"
  ;;
verify)
  login "$password" || { echo "cannot sign in" >&2; exit 1; }
  id=$(api thirdparties | jq -re '.[] | select(.name == "Kept company" and .email == "keeper@example.com") | .id') || { echo "the company or the key is gone" >&2; exit 1; }
  file=$(api "documents/download?modulepart=societe&original_file=$id/kept.txt" | jq -re .content | base64 -d)
  [ "$file" = "Kept file" ] || { echo "the file of the company is gone" >&2; exit 1; }
  ;;
esac
