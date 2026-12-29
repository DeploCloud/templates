#!/bin/sh
# A pad with its text and history, and a plugin the administrator adds from the page. The plugin comes from npmjs.org.
set -eu
url=$2
box=$3-etherpad-1
for _ in $(seq 30); do
  curl -fsS -m 10 "$url/health" >/dev/null 2>&1 && break
  sleep 2
done
# plugins [name]: the plugins that run, after installing one.
plugins() {
  docker exec -i -w /opt/etherpad-lite/src "$box" node - "${1:-}" <<'JS'
const {io} = require("socket.io-client");
const site = "http://127.0.0.1:9001";
const plugin = process.argv[2];
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("the plugins page does not answer"), 120000);
(async () => {
  const login = await fetch(`${site}/admin-auth/`, {
    method: "POST",
    headers: {authorization: `Basic ${Buffer.from(`admin:${process.env.ADMIN_PASSWORD}`).toString("base64")}`},
  });
  if (!login.ok) fail(`cannot log in: ${login.status}`);
  const cookie = login.headers.getSetCookie().map((line) => line.split(";")[0]).join("; ");
  const page = io(`${site}/pluginfw/installer`, {extraHeaders: {cookie}});
  page.on("results:installed", ({installed}) => { console.log(installed.map(({name}) => name).join("\n")); process.exit(0); });
  page.on("finished:install", ({error}) => error ? fail(error) : page.emit("getInstalled"));
  page.on("connect", () => plugin ? page.emit("install", plugin) : page.emit("getInstalled"));
})();
JS
}
case $1 in
seed)
  for words in "Kept draft" "Kept text"; do
    echo "$words" | curl -fsS -m 30 -H "Cookie: token=t.KeptByDeploIn2026xxx" -F "file=@-;filename=kept.txt;type=text/plain" "$url/p/kept/import" | jq -e '.code == 0' >/dev/null
  done
  plugins ep_headings2 | grep -qx ep_headings2 || { echo "the plugin does not install" >&2; exit 1; }
  ;;
verify)
  text=$(curl -fsS -m 30 "$url/p/kept/export/txt") || { echo "the pad is gone" >&2; exit 1; }
  case $text in *"Kept text"*) ;; *) echo "the pad lost its text: $text" >&2; exit 1 ;; esac
  curl -fsS -m 30 "$url/p/kept/export/etherpad" | grep -q "Kept draft" || { echo "the pad lost its history" >&2; exit 1; }
  found=$(plugins)
  echo "$found" | grep -qx ep_headings2 || { echo "the plugin is gone: $found" >&2; exit 1; }
  ;;
esac
