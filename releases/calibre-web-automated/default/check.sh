#!/bin/sh
# A book the administrator uploads, that the app takes into its library, on a shelf.
set -eu
url=$2
password=$(docker exec "$3-calibre-web-automated-1" printenv ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" "$url/$path" "$@"
}
token() { web "$1" | grep -o 'name="csrf_token" value="[^"]*"' | head -n 1 | sed 's/.*value="//; s/"$//'; }
login() {
  : >"$work/jar"
  web login -o /dev/null --data-urlencode "csrf_token=$(token login)" -d username=admin --data-urlencode "password=$1"
  [ "$(web ajax/listbooks -o /dev/null -w '%{http_code}' 2>/dev/null)" = 200 ]
}
book() { web ajax/listbooks | jq -re '.rows[] | select(.title == "Kept book") | .id'; }
for _ in $(seq 40); do
  [ -n "$(token login 2>/dev/null)" ] && break
  sleep 3
done
login "$password" || { echo "cannot sign in" >&2; exit 1; }
case $1 in
seed)
  python3 -c '
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as book:
    book.writestr("mimetype", "application/epub+zip")
    book.writestr("META-INF/container.xml", """<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>""")
    book.writestr("book.opf", """<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Kept book</dc:title><dc:creator>Keeper</dc:creator><dc:language>en</dc:language><dc:identifier id="id">kept-book</dc:identifier></metadata><manifest><item id="page" href="page.xhtml" media-type="application/xhtml+xml"/><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest><spine toc="ncx"><itemref idref="page"/></spine></package>""")
    book.writestr("toc.ncx", """<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head/><docTitle><text>Kept book</text></docTitle><navMap><navPoint id="a" playOrder="1"><navLabel><text>Page</text></navLabel><content src="page.xhtml"/></navPoint></navMap></ncx>""")
    book.writestr("page.xhtml", """<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Page</title></head><body><p>Kept words</p></body></html>""")' "$work/kept.epub"
  web upload -o /dev/null -F "csrf_token=$(token me)" -F "btn-upload=@$work/kept.epub;type=application/epub+zip"
  id=
  for _ in $(seq 45); do
    id=$(book 2>/dev/null) && break
    sleep 4
  done
  [ -n "$id" ] || { echo "the app does not take the book: $(docker logs --tail 40 "$3-calibre-web-automated-1" 2>&1)" >&2; exit 1; }
  web shelf/create -o /dev/null --data-urlencode "csrf_token=$(token shelf/create)" -d "title=Kept shelf"
  shelf=$(web shelf/create | grep -o '/shelf/[0-9][0-9]*' | head -n 1)
  web "shelf/add/${shelf#/shelf/}/$id" -o /dev/null --data-urlencode "csrf_token=$(token shelf/create)"
  ;;
verify)
  id=$(book) || { echo "the book is gone" >&2; exit 1; }
  web "download/$id/epub/kept.epub" >"$work/kept.epub"
  python3 -c 'import sys, zipfile; assert "Kept words" in "".join(zipfile.ZipFile(sys.argv[1]).read(n).decode("utf-8", "replace") for n in zipfile.ZipFile(sys.argv[1]).namelist() if n.endswith("html"))' "$work/kept.epub" ||
    { echo "the file of the book is gone" >&2; exit 1; }
  shelf=$(web shelf/create | grep -o '/shelf/[0-9][0-9]*' | head -n 1)
  web "${shelf#/}" | tee "$work/shelf" | grep -q 'Kept shelf' && grep -q 'Kept book' "$work/shelf" || { echo "the shelf is gone" >&2; exit 1; }
  rm "$work/jar"
  ! login admin123 || { echo "the password everybody knows opens it" >&2; exit 1; }
  ;;
esac
