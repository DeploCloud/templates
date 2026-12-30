#!/bin/sh
# It keeps nothing: the admin opens a room, a guest joins it, and the call offer of one reaches the other.
set -eu
password=$(docker exec "$3-mirotalk-1" printenv HOST_USERS | cut -d : -f 2)
exec node --input-type=module - "$@" "$password" <<'JS'
const [step, url, , password] = process.argv.slice(2);
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("the two people do not meet"), 30_000);
const login = (secret) => fetch(`${url}/login`, {
  method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ username: "admin", password: secret }),
});
if (step === "seed") {
  if ((await login("Wrong-2026")).status !== 401) fail("a wrong password opens the app");
  process.exit(0);
}
const answer = await login(password);
if (!answer.ok) fail(`cannot log in: ${answer.status}`);
const { message: token } = await answer.json();
const room = `kept-${Date.now()}`;
const person = (name, peer_token, on) => {
  const socket = new WebSocket(`${url.replace("http", "ws")}/socket.io/?EIO=4&transport=websocket`);
  const send = (event, data) => socket.send(`42${JSON.stringify([event, data])}`);
  socket.onerror = () => fail("the page cannot connect");
  socket.onmessage = ({ data }) => {
    if (data === "2") socket.send("3");
    else if (data.startsWith("0")) socket.send("40");
    else if (data.startsWith("40")) send("join", { channel: room, peer_uuid: name, peer_name: name, peer_token, peer_video: false, peer_audio: false, peer_info: {} });
    else if (data.startsWith("42")) { const [event, message] = JSON.parse(data.slice(2)); on[event]?.(message, send); }
  };
};
const guest = () => person("guest", undefined, {
  unauthorized: () => fail("the guest is not let in"),
  addPeer: ({ peer_id }, send) => send("relaySDP", { peer_id, session_description: { type: "offer", sdp: "Kept offer" } }),
});
person("stranger", undefined, {
  serverInfo: () => fail("a stranger opens a room without the password"),
  unauthorized: () => person("admin", token, {
    unauthorized: () => fail("the admin is not let in"),
    serverInfo: guest,
    sessionDescription: ({ session_description }) => (session_description.sdp === "Kept offer" ? process.exit(0) : fail("the offer is another one")),
  }),
});
JS
