#!/bin/sh
# An account with a playlist, a watched video and a preference, through the app's own API.
set -eu
url=$2
json="Content-Type: application/json"
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Cookie: SID=$sid" "$url/api/v1/auth/$path" "$@"
}
login() {
  sid=$(curl -sS -m 30 -o /dev/null -D - "$url/login?type=invidious" -d email=keeper -d password=Kept-by-Deplo-2026 "$@" | sed -n 's/^set-cookie: SID=\([^;]*\).*/\1/Ip')
  [ -n "$sid" ] || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  # The sign-up shows a clock and asks for its time: this tries each time against the answer the page carries.
  page=$(curl -sS -m 30 "$url/login?type=invidious" -d email=keeper -d password=Kept-by-Deplo-2026)
  captcha=$(printf '%s' "$page" | KEY=$(docker exec "$3-invidious-1" printenv INV_HMAC_KEY) python3 -c '
import hashlib, hmac, html, json, os, re, sys
token = html.unescape(re.search(r"name=\"token\[0\]\" value=\"([^\"]*)\"", sys.stdin.read()).group(1))
for n in range(12 ** 3):
    time = "%d:%02d:%02d" % (n // 144 or 12, n // 12 % 12 * 5, n % 12 * 5)
    if hmac.new(os.environ["KEY"].encode(), time.encode(), hashlib.sha256).hexdigest() == json.loads(token)["session"]:
        print(time + " " + token)')
  login -d "answer=${captcha%% *}" --data-urlencode "token[0]=${captcha#* }"
  api import/invidious -H "$json" --data '{
    "watch_history": ["dQw4w9WgXcQ"], "preferences": {"dark_mode": "dark", "max_results": 33},
    "playlists": [{"title": "Kept playlist", "description": "Kept text", "privacy": "Private", "videos": []}]
  }'
  ;;
verify)
  login
  api playlists | jq -e '.[] | select(.title == "Kept playlist" and .description == "Kept text")' >/dev/null || { echo "the playlist is gone" >&2; exit 1; }
  api history | jq -e 'index("dQw4w9WgXcQ") != null' >/dev/null || { echo "the watched video is gone" >&2; exit 1; }
  api preferences | jq -e '.dark_mode == "dark" and .max_results == 33' >/dev/null || { echo "the preference is gone" >&2; exit 1; }
  ;;
esac
