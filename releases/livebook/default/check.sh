#!/bin/sh
# A notebook and a secret, the way the app's own pages send them: they are alive and use a socket.
set -eu
url=$2
app=$3-livebook-1
password=$(docker exec "$app" printenv LIVEBOOK_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$work/jar" -c "$work/jar" "$url/$path" "$@"
}
login() {
  csrf=$(web authenticate | sed -n 's/.*name="_csrf_token"[^>]*value="\([^"]*\)".*/\1/p' | head -n 1)
  web authenticate -o /dev/null --data-urlencode "_csrf_token=$csrf" --data-urlencode "password=$password"
  [ "$(web settings -o /dev/null -w '%{http_code}')" = 200 ] || { echo "cannot log in" >&2; exit 1; }
}
# live <page> <form id> <event> <values>: opens the page and sends its form, done when the app goes to the next page.
live() {
  node - "$url" "$(awk '$6 {printf "%s=%s; ", $6, $7}' "$work/jar")" "$@" <<'JS'
const [base, cookie, page, form, event, value] = process.argv.slice(2);
const headers = { Cookie: cookie };
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail(`${page} does not answer`), 30_000);
fetch(`${base}/${page}`, { headers }).then(async (answer) => {
  const text = await answer.text();
  const find = (pattern, where = text) => (where.match(pattern) ?? fail(`no ${pattern} in ${page}: ${text.slice(0, 3000)}`))[1];
  const unescape = (value) => value.replaceAll("&quot;", '"').replaceAll("&amp;", "&");
  const main = find(/(<[^>]*data-phx-main[^>]*>)/);
  const topic = `lv:${find(/ id="([^"]*)"/, main)}`;
  const token = find(/(<meta[^>]*csrf-token[^>]*>)/).match(/content="([^"]*)"/)[1];
  const cookies = [cookie, ...answer.headers.getSetCookie().map((one) => one.split(";")[0])].join("; ");
  const target = Number(find(/phx-target="(\d+)"/, find(new RegExp(`(<form[^>]*id="${form}"[^>]*>)`))));
  const socket = new WebSocket(`${base.replace("http", "ws")}/live/websocket?_csrf_token=${encodeURIComponent(token)}&vsn=2.0.0`, { headers: { Cookie: cookies } });
  const send = (ref, name, payload) => socket.send(JSON.stringify(["1", ref, topic, name, payload]));
  socket.onerror = (error) => fail(`no socket: ${error.message}`);
  socket.onopen = () => send("1", "phx_join", {
    url: `${base}/${page}`, params: { _csrf_token: token, _mounts: 0 },
    session: unescape(find(/data-phx-session="([^"]*)"/, main)), static: unescape(find(/data-phx-static="([^"]*)"/, main)),
  });
  socket.onmessage = ({ data }) => {
    const [, ref, , name, payload] = JSON.parse(data);
    const response = name === "phx_reply" ? payload.response : { [name]: payload };
    if (response.live_redirect ?? response.live_patch) process.exit(0);
    if (name !== "phx_reply") return;
    if (payload.status !== "ok") fail(`${page} refused: ${data.slice(0, 2000)}`);
    if (ref === "1") send("2", "event", { type: "form", event, value, cid: target });
  };
});
JS
}
saved() { docker exec "$app" find /data/autosaved -name '*.livemd' -exec grep -l 'Kept text' {} + | head -n 1; }
login
case $1 in
seed)
  live hub/personal-hub/secrets/new secrets-form save "secret[name]=KEPT&secret[value]=Kept-by-Deplo-2026&secret[hub_id]=personal-hub&secret[deployment_group_id]="
  live open/source import-source import "data[source]=%23+Kept+notebook%0A%0A%23%23+Section%0A%0AKept+text%0A%0A%60%60%60elixir%0AIO.puts%28%22Kept%22%29%0A%60%60%60%0A"
  for _ in $(seq 30); do
    [ -z "$(saved 2>/dev/null)" ] || break
    sleep 1
  done
  ;;
verify)
  file=$(saved 2>/dev/null) && [ -n "$file" ] || { echo "the notebook is gone" >&2; exit 1; }
  session=$(web "open?path=$file" -o /dev/null -w '%{redirect_url}')
  notebook=$(web "${session#"$url/"}/download/export/livemd?include_outputs=false")
  echo "$notebook" | grep -q "# Kept notebook" && echo "$notebook" | grep -qF 'IO.puts("Kept")' || { echo "the notebook lost its text: $notebook" >&2; exit 1; }
  web hub/personal-hub/secrets/edit/KEPT | grep -q 'value="Kept-by-Deplo-2026"' || { echo "the secret is gone" >&2; exit 1; }
  ;;
esac
