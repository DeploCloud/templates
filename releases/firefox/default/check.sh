#!/bin/sh
# The login a site left in the browser, and a file uploaded from the page. The site is a small one in the app's
# container, which the browser opens like any other.
set -eu
url=$2
box=$3-firefox-1
password=$(docker exec "$box" printenv PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/$path" "$@"
}
visit() {
  docker exec -i -u abc "$box" python3 - "$1" <<'PY'
import glob, http.server, subprocess, sys, time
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
def stored():
    return any(b"Kept-by-Deplo-2026" in open(f, "rb").read() for f in glob.glob("/config/.config/mozilla/firefox/*/cookies.sqlite*"))
# With the environment of the running browser, the command opens the page in it.
def visit():
    pid = subprocess.run(["pgrep", "-o", "-x", "firefox"], capture_output=True, text=True).stdout.strip()
    if pid:
        env = dict(v.split("=", 1) for v in open(f"/proc/{pid}/environ").read().split("\0") if "=" in v)
        subprocess.Popen(["firefox", "http://127.0.0.1:8099/"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
for second in range(90):
    if second % 20 == 10:
        visit()
    site.handle_request()
    if seen:
        break
else:
    sys.exit("the browser does not open the site")
if sys.argv[1] == "verify":
    if "kept=Kept-by-Deplo-2026" not in seen[0]:
        sys.exit("the login is gone")
else:
    for _ in range(60):
        if stored():
            break
        time.sleep(1)
    else:
        sys.exit("the browser did not write the login")
PY
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "the page asks for no password" >&2; exit 1; }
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
