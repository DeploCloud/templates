#!/bin/sh
# Keeps no data: the gate refuses who has no password, and lets the user read a page the app fetches.
set -eu
[ "$1" != seed ] || exit 0
password=$(docker exec "$3-13ft-auth-1" printenv ADMIN_PASSWORD)
for _ in $(seq 30); do
  code=$(curl -s -m 10 -o /dev/null -w '%{http_code}' -u "admin:$password" "$2/") || true
  [ "$code" != 200 ] || break
  sleep 1
done
[ "$(curl -s -m 10 -o /dev/null -w '%{http_code}' "$2/")" = 401 ] || { echo "it opens without a password" >&2; exit 1; }
docker exec -d "$3-13ft-1" timeout 60 python3 -c 'from http.server import BaseHTTPRequestHandler, HTTPServer
class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(b"<html><head><title>Kept page</title></head><body><article><p>" + b"Kept text. " * 200 + b"</p></article></body></html>")
HTTPServer(("127.0.0.1", 9999), Page).serve_forever()'
sleep 2
page=$(curl -fsS -m 60 -u "admin:$password" "$2/article" --data-urlencode "link=http://127.0.0.1:9999/kept")
echo "$page" | grep -q "Kept text" || { echo "it does not show the page: $(echo "$page" | head -c 600)" >&2; exit 1; }
