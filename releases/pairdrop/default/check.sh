#!/bin/sh
# It keeps nothing: two devices meet in a room, and one reaches the other.
set -eu
curl -fsS -m 30 "$2/" | grep -q "<title>PairDrop" || { echo "the page is not the app's" >&2; exit 1; }
exec node - "$2" <<'JS'
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("the two devices do not meet"), 30_000);
const device = (on) => {
  const socket = new WebSocket(`${process.argv[2].replace("http", "ws")}/server?webrtc_supported=true`);
  const send = (message) => socket.send(JSON.stringify(message));
  socket.onerror = () => fail("the page cannot connect");
  socket.onmessage = ({ data }) => { const message = JSON.parse(data); on[message.type]?.(message, send); };
};
device({
  "display-name": (_, send) => send({ type: "create-public-room" }),
  "public-room-created": ({ roomId }) => device({
    "display-name": (_, send) => send({ type: "join-public-room", publicRoomId: roomId, createIfInvalid: false }),
    signal: ({ kept }) => (kept === "Kept text" ? process.exit(0) : fail("the message is another one")),
  }),
  "peer-joined": ({ peer, roomId }, send) => send({ type: "signal", to: peer.id, roomType: "public-id", roomId, kept: "Kept text" }),
});
JS
