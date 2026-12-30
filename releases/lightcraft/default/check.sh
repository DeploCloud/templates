#!/bin/sh
# It keeps nothing on the server: a real browser opens the page and the app has to start and answer.
set -eu
[ "$1" != seed ] || exit 0
profile=$(mktemp -d)
trap 'kill "$chrome" 2>/dev/null || true; wait "$chrome" 2>/dev/null || true; for _ in 1 2 3 4 5; do rm -rf "$profile" 2>/dev/null && break; sleep 1; done' EXIT
google-chrome --headless=new --no-sandbox --enable-unsafe-swiftshader --remote-debugging-port=0 --user-data-dir="$profile" "$2/" 2>"$profile/log" &
chrome=$!
PROFILE=$profile URL=$2 node -e '
const { readFileSync } = require("node:fs");
const ready = `(async () => { const info = JSON.parse(await lightcraft.command("library.info", "{}")); return typeof info === "object" && !document.getElementById("lightcraft_loading") || JSON.stringify(info) + document.body.innerText; })()`;
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
(async () => {
  let page;
  for (let i = 0; !page && i < 60; i++, await sleep(500))
    try {
      const port = readFileSync(process.env.PROFILE + "/DevToolsActivePort", "utf8").split("\n")[0];
      page = (await (await fetch("http://127.0.0.1:" + port + "/json")).json()).find(({ url }) => url.startsWith(process.env.URL));
    } catch {}
  if (!page) throw new Error("the browser did not open the page");
  const socket = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((open) => socket.addEventListener("open", open, { once: true }));
  let last;
  for (let i = 1; i <= 120; i++, await sleep(1000)) {
    const answer = new Promise((done) => socket.addEventListener("message", ({ data }) => done(JSON.parse(data).result), { once: true }));
    socket.send(JSON.stringify({ id: i, method: "Runtime.evaluate", params: { expression: ready, awaitPromise: true, returnByValue: true } }));
    const { result, exceptionDetails } = await answer;
    if (result.value === true) process.exit(0);
    last = exceptionDetails?.exception?.description ?? result.value;
  }
  throw new Error("the app did not start: " + last);
})().catch((error) => { console.error(error.message); process.exit(1); });
'
