#!/bin/sh
# An account, a site with a visit and an API key that reads its statistics, the way the app's own pages do it.
set -eu
url=$2
key=kept-by-deplo-2026-kept-by-deplo-2026
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url$path" "$@"
}
form() {
  page=$1
  path=$2
  shift 2
  csrf=$(web "$page" | grep -o 'name="_csrf_token"[^>]*value="[^"]*"' | head -n 1 | sed 's/.* value="//; s/"$//')
  web "$path" -o /dev/null -w '%{http_code} %{redirect_url}\n' --data-urlencode "_csrf_token=$csrf" "$@"
}
# The page to register is alive: it sends its form through a socket.
register() {
  node - "$url" <<'JS'
const base = process.argv[2];
const headers = { Host: "app.example.com", "X-Forwarded-Proto": "https", Origin: "https://app.example.com" };
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("the page to register does not answer"), 30_000).unref();
const http = require("http");
http.get(`${base}/register`, { headers }, (answer) => {
  let page = "";
  answer.on("data", (more) => (page += more)).on("end", () => {
    const find = (pattern) => (page.match(pattern) ?? fail(`no ${pattern} in ${page.slice(0, 2000)}`))[1];
    const main = find(/(<[^>]*data-phx-main[^>]*>)/);
    const topic = `lv:${main.match(/ id="([^"]*)"/)[1]}`;
    const token = find(/name="csrf-token" content="([^"]*)"/);
    const cookie = answer.headers["set-cookie"].map((one) => one.split(";")[0]).join("; ");
    const socket = new WebSocket(`${base.replace("http", "ws")}/live/websocket?_csrf_token=${encodeURIComponent(token)}&vsn=2.0.0`, { headers: { ...headers, Cookie: cookie } });
    const send = (ref, event, payload) => socket.send(JSON.stringify(["1", ref, topic, event, payload]));
    socket.onerror = (error) => fail(`no socket: ${error.message}`);
    socket.onopen = () => send("1", "phx_join", {
      url: "https://app.example.com/register", params: { _csrf_token: token, _mounts: 0 },
      session: main.match(/data-phx-session="([^"]*)"/)[1], static: main.match(/data-phx-static="([^"]*)"/)[1],
    });
    socket.onmessage = ({ data }) => {
      const [, ref, , event, { status, response }] = JSON.parse(data);
      if (event !== "phx_reply") return;
      if (status !== "ok") fail(`refused: ${data}`);
      if (ref === "2") return /phx-trigger-action/.test(data) ? process.exit(0) : fail(`not registered: ${data}`);
      const user = { name: "Keeper", email: "keeper@example.com", password: "Kept-by-Deplo-2026", password_confirmation: "Kept-by-Deplo-2026" };
      send("2", "event", { type: "form", event: "register", value: new URLSearchParams(Object.entries(user).map(([name, value]) => [`user[${name}]`, value])).toString() });
    };
  });
});
JS
}
login() {
  : >"$jar"
  form /login /login --data-urlencode "user[email]=keeper@example.com" --data-urlencode "user[password]=Kept-by-Deplo-2026" >/dev/null
  web /sites | grep -q "keeper@example.com" || { echo "cannot log in" >&2; exit 1; }
}
visits() {
  curl -fsS -m 30 -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/api/v2/query" \
    --data '{"site_id": "kept.example.com", "metrics": ["pageviews"], "date_range": "all", "dimensions": ["event:page"]}' |
    jq -e '.results == [{"dimensions": ["/kept"], "metrics": [1]}]' >/dev/null
}
case $1 in
seed)
  register
  login
  form /sites/new /sites --data-urlencode "site[domain]=kept.example.com" --data-urlencode "site[timezone]=Etc/UTC" >/dev/null
  form /settings/api-keys/new /settings/api-keys --data-urlencode "api_key[name]=Kept key" -d "api_key[type]=stats_api" -d "api_key[key]=$key" >/dev/null
  # It drops the visits of a site it has not noticed yet.
  for _ in $(seq 60); do
    curl -fsS -m 30 -o /dev/null -D - "$url/api/event" -H "Content-Type: application/json" -H "X-Forwarded-For: 81.2.69.142" \
      -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36" \
      --data '{"name": "pageview", "url": "https://kept.example.com/kept", "domain": "kept.example.com"}' | grep -qi "^x-plausible-dropped" || break
    sleep 2
  done
  for _ in $(seq 30); do
    visits 2>/dev/null && exit
    sleep 1
  done
  echo "the visit was not counted" >&2
  exit 1
  ;;
verify)
  login
  web /sites | grep -q "kept.example.com" || { echo "the site is gone" >&2; exit 1; }
  visits || { echo "its visits are gone, or the API key" >&2; exit 1; }
  ;;
esac
