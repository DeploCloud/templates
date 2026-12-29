#!/bin/sh
# The login a site left in the browser, and a file uploaded from the page. The site is a small one in the app's
# container, which the browser opens like any other.
set -eu
url=$2
box=$3-ungoogled-chromium-1
password=$(docker exec "$box" printenv PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
visit() {
  docker exec -i -u abc -e HOME=/config -e DISPLAY=:0 -e PIXELFLUX_WAYLAND=false "$box" python3 - "$1" <<'PY'
import http.server, os, subprocess, sys, time
seen = []
class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        if sys.argv[1] == "seed":
            self.send_header("Set-Cookie", "kept=Kept-by-Deplo-2026; Max-Age=31536000")
        self.end_headers()
        self.wfile.write(b"<title>Kept site</title>")
        seen.append(self.headers.get("Cookie", ""))
    def log_message(self, *_):
        pass
site = http.server.HTTPServer(("127.0.0.1", 8099), Site)
site.timeout = 1
for _ in range(60):
    if os.path.lexists("/config/.config/chromium/SingletonSocket"):
        break
    time.sleep(1)
subprocess.Popen(["wrapped-chromium", "http://127.0.0.1:8099/"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for _ in range(60):
    site.handle_request()
    if seen:
        break
else:
    sys.exit("the browser does not open the site")
if sys.argv[1] == "seed":
    # The browser writes its cookies every 30 seconds.
    time.sleep(35)
elif "kept=Kept-by-Deplo-2026" not in seen[0]:
    sys.exit("the login is gone")
PY
}
case $1 in
seed)
  api upload -H "X-Upload-Path: kept.txt" -H "Content-Type: application/octet-stream" --data-binary "Kept file" >/dev/null
  visit seed
  ;;
verify)
  visit verify
  [ "$(api files/kept.txt)" = "Kept file" ] || { echo "the uploaded file is gone" >&2; exit 1; }
  ;;
esac
