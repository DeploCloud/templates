#!/bin/sh
# A changed password, an IRC network with its own password, a channel and what was said there, sent through the
# socket the app's page uses. The IRC server is a small one started next to the app, only for the first part.
set -eu
app=$3-the-lounge-1
[ "$1" != seed ] || docker exec -d "$app" node -e '
  setTimeout(() => process.exit(), 120000);
  require("net").createServer((client) => {
    const say = (line) => client.write(`:kept.example.com ${line}\r\n`);
    client.on("error", () => {});
    client.on("data", (data) => {
      for (const line of String(data).split("\r\n")) {
        const [command, value] = line.split(" ");
        if (command === "USER") say("001 keeper :Welcome keeper"), say("376 keeper :End");
        if (command === "PING") say(`PONG kept ${value}`);
        if (command === "JOIN") client.write(`:keeper!keeper@example.com JOIN ${value}\r\n`), say(`353 keeper = ${value} :keeper`), say(`366 keeper ${value} :End`);
      }
    });
  }).listen(6667, "127.0.0.1");'
node - "$1" "$2" "$(docker exec "$app" printenv THELOUNGE_USER)" "$(docker exec "$app" printenv THELOUNGE_PASSWORD)" <<'JS'
const [what, base, user, first] = process.argv.slice(2);
const kept = "Kept-by-Deplo-2026";
const fail = (why) => { console.error(why); process.exit(1); };
let step = "no answer to the login";
setTimeout(() => fail(step), 60_000);
const socket = new WebSocket(`${base.replace("http", "ws")}/socket.io/?EIO=4&transport=websocket`);
const send = (...event) => socket.send(`42${JSON.stringify(event)}`);
const waits = new Map();
const next = (name, want = () => true) => new Promise((done) => waits.set(name, (data) => want(data) && done(data)));
socket.onerror = (error) => fail(`no socket: ${error.message}`);
socket.onmessage = ({ data }) => {
  if (data[0] === "0") socket.send("40");
  if (data === "2") socket.send("3");
  if (!data.startsWith("42")) return;
  const [name, value] = JSON.parse(data.slice(2));
  if (name === "auth:failed") fail("cannot log in");
  waits.get(name)?.(value);
};
const said = (uuid) => {
  const found = next("search:results", ({ results }) => results.some(({ text }) => text === "Kept message"));
  send("search", { networkUuid: uuid, channelName: "#kept", searchTerm: "Kept message", offset: 0 });
  return found;
};
(async () => {
  await next("auth:start");
  const start = next("init");
  send("auth:perform", { user, password: what === "seed" ? first : kept });
  const { networks } = await start;
  if (what === "seed") {
    step = "the password does not change";
    const changed = next("change-password");
    send("change-password", { old_password: first, new_password: kept, verify_password: kept });
    if (!(await changed).success) fail(step);
    step = "the channel is not joined";
    const added = next("network");
    const joined = next("channel:state", ({ state }) => state === 1);
    send("network:new", { name: "Kept network", host: "127.0.0.1", port: 6667, nick: "keeper", username: "keeper", realname: "Keeper", password: kept, join: "#kept" });
    const { network } = await added;
    await joined;
    step = "the message is not kept";
    send("input", { target: network.channels.find(({ name }) => name === "#kept").id, text: "Kept message" });
    await new Promise((done) => setTimeout(done, 2000));
    await said(network.uuid);
    // The app writes its settings up to 20 seconds later.
    await new Promise((done) => setTimeout(done, 21000));
  } else {
    const network = networks.find(({ name }) => name === "Kept network") ?? fail("the network is gone");
    if (!network.channels.some(({ name }) => name === "#kept")) fail("the channel is gone");
    step = "the message is gone";
    await said(network.uuid);
    step = "the network lost its settings";
    const info = next("network:info");
    send("network:get", network.uuid);
    if ((await info).password !== kept) fail("the network lost its password");
  }
  process.exit(0);
})();
JS
