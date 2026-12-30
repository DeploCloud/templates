#!/bin/sh
# A place with its price, a drive read from an exported file and a dashboard, the way the app's own pages do it.
set -eu
url=$2
password=$(docker exec "$3-teslamate-gateway-1" printenv TESLAMATE_PASSWORD)
user=admin:$password
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -u "$user" -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/$path" "$@"
}
charts() {
  # The charts start after the app.
  for _ in $(seq 60); do
    jq -n --arg password "$password" '{user: "admin", password: $password}' | web grafana/login --data @- >/dev/null 2>&1 && return
    sleep 2
  done
  echo "cannot log in to the charts" >&2
  exit 1
}
# The app's pages are alive: they send their forms through a socket.
form() {
  node - "$url" "$user" "$@" <<'JS'
const [base, user, page, event, value] = process.argv.slice(2);
const headers = { Authorization: `Basic ${btoa(user)}`, Origin: "https://app.example.com" };
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail(`${page} does not answer`), 30_000);
fetch(`${base}/${page}`, { headers }).then(async (answer) => {
  const text = await answer.text();
  const find = (pattern, where = text) => (where.match(pattern) ?? fail(`no ${pattern} in ${text.slice(0, 2000)}`))[1];
  const main = find(/(<[^>]*data-phx-main[^>]*>)/);
  const topic = `lv:${find(/ id="([^"]*)"/, main)}`;
  const token = find(/content="([^"]*)" name="csrf-token"|name="csrf-token" content="([^"]*)"/) ?? find(/name="csrf-token" content="([^"]*)"/);
  const cookie = answer.headers.getSetCookie().map((one) => one.split(";")[0]).join("; ");
  const socket = new WebSocket(`${base.replace("http", "ws")}/live/websocket?_csrf_token=${encodeURIComponent(token)}&vsn=2.0.0`, { headers: { ...headers, Cookie: cookie } });
  const send = (ref, name, payload) => socket.send(JSON.stringify(["1", ref, topic, name, payload]));
  socket.onerror = (error) => fail(`no socket: ${error.message}`);
  socket.onopen = () => send("1", "phx_join", {
    url: `https://app.example.com/${page}`, params: { _csrf_token: token, _mounts: 0 },
    session: find(/data-phx-session="([^"]*)"/, main), static: find(/data-phx-static="([^"]*)"/, main),
  });
  socket.onmessage = ({ data }) => {
    const [, ref, , name, { status }] = JSON.parse(data);
    if (name !== "phx_reply") return;
    if (status !== "ok") fail(`refused: ${data}`);
    if (ref === "2") process.exit(0);
    send("2", "event", { type: "form", event, value });
  };
});
JS
}
# The app reads the exported files when it starts, and nothing else until they are taken away.
restart() {
  docker restart "$3-teslamate-1" >/dev/null
  for _ in $(seq 60); do
    web "$4" -o /dev/null 2>/dev/null && break
    sleep 1
  done
}
case $1 in
seed)
  form geo-fences/new save "geo_fence[name]=Kept+place&geo_fence[latitude]=48.1371&geo_fence[longitude]=11.5754&geo_fence[radius]=50&geo_fence[billing_type]=per_kwh&geo_fence[cost_per_unit]=0.42&geo_fence[session_fee]="
  charts
  web grafana/api/dashboards/db --data '{"dashboard": {"uid": "kept", "title": "Kept dashboard"}}' >/dev/null
  awk 'BEGIN {
    print "Date,id,vehicle_id,vin,display_name,state,shift_state,speed,latitude,longitude,odometer,battery_level,battery_range,ideal_battery_range,est_battery_range,charging_state,outside_temp,inside_temp"
    for (i = 0; i < 20; i++) printf "2026-01-31 10:%02d:00,1,1,5YJSA1KEPT0000001,Kept car,online,%s,%d,%.4f,11.5754,%.2f,80,200,250,190,Disconnected,10.0,20.0\n",
      i, (i > 3 && i < 12 ? "D" : "P"), (i > 3 && i < 12 ? 30 : 0), 48.1371 + (i < 4 ? 0 : i > 12 ? 8 : i - 4) / 100, 1000 + (i < 4 ? 0 : i > 12 ? 8 : i - 4)
  }' | docker exec -i -u 0 "$3-teslamate-1" sh -c 'cat >/opt/app/import/TeslaFi12026.csv'
  restart "$@" import
  form import import "settings[timezone]=Etc/UTC"
  for _ in $(seq 60); do
    page=$(web import)
    case $page in *mdi-check-bold* | *mdi-alert-circle*) break ;; esac
    sleep 1
  done
  case $page in *mdi-check-bold*) ;; *) echo "the drive was not read: $page" >&2; exit 1 ;; esac
  sleep 3
  docker exec -u 0 "$3-teslamate-1" rm /opt/app/import/TeslaFi12026.csv
  restart "$@" geo-fences
  ;;
verify)
  web geo-fences | grep -q "Kept place" || { echo "the place is gone" >&2; exit 1; }
  drive=$(web drive/1/gpx) || { echo "the drive is gone" >&2; exit 1; }
  echo "$drive" | grep -q 'lat="48.17' || { echo "the drive lost its way: $drive" >&2; exit 1; }
  charts
  web grafana/api/dashboards/uid/kept | jq -e '.dashboard.title == "Kept dashboard"' >/dev/null || { echo "the dashboard is gone" >&2; exit 1; }
  ;;
esac
