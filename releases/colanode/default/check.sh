#!/bin/sh
# An account, a channel in a private space, and a message with a file, written and read back the way the app syncs them.
set -eu
exec docker exec -i -w /app "$3-colanode-1" node --input-type=module - "$1" <<'JS'
import { randomBytes } from "node:crypto";
import * as Y from "yjs";

const mode = process.argv[2];
const base = "http://127.0.0.1:3000/api/client/v1";
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("the app does not answer in time"), 90_000).unref();

let token;
const api = async (path, options = {}) => {
  const answer = await fetch(`${base}/${path}`, { ...options, headers: { ...(token && { Authorization: `Bearer ${token}` }), ...options.headers } });
  if (!answer.ok) throw new Error(`${path} answers ${answer.status} ${await answer.text()}`);
  return answer;
};
const json = async (path, body) => (await api(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) })).json();
const account = { email: "keeper@example.com", password: "Kept-by-Deplo-2026" };
const session = await json(mode === "seed" ? "auth/email/register" : "auth/email/login", mode === "seed" ? { name: "Keeper", ...account } : account)
  .catch((error) => fail(`cannot log in: ${error.message}`));
token = session.token;
const [workspace] = session.workspaces;
const user = workspace.user.id;

// An id is a ULID with the kind of thing at its end.
const id = (kind) => {
  let time = Date.now();
  let head = "";
  for (let i = 0; i < 10; i++, time = Math.floor(time / 32)) head = "0123456789abcdefghjkmnpqrstvwxyz"[time % 32] + head;
  return head + [...randomBytes(16)].map((byte) => "0123456789abcdefghjkmnpqrstvwxyz"[byte % 32]).join("") + kind;
};
const shared = (value) => {
  if (Array.isArray(value)) return Y.Array.from(value.map(shared));
  if (value && typeof value === "object") return new Y.Map(Object.entries(value).map(([key, one]) => [key, key === "text" ? new Y.Text(one) : shared(one)]));
  return value;
};
const create = async (kind, attributes, node = id(kind)) => {
  const doc = new Y.Doc();
  doc.transact(() => { for (const [key, value] of Object.entries(attributes)) doc.getMap("object").set(key, shared(value)); });
  const createdAt = new Date().toISOString();
  const data = Buffer.from(Y.encodeStateAsUpdate(doc)).toString("base64");
  const { results } = await json(`workspaces/${workspace.id}/mutations`, { mutations: [{ id: id("mu"), createdAt, type: "node.create", data: { nodeId: node, updateId: id("ud"), createdAt, data } }] });
  if (results[0].status !== 201) fail(`cannot create the ${attributes.type}: ${JSON.stringify(results)}`);
  return node;
};

// Everything the app sends a new device: the spaces first, then what is in them.
const sync = async () => {
  const { id: socketId } = await (await api("sockets", { method: "POST" })).json();
  const socket = new WebSocket(`${base.replace("http", "ws")}/sockets/${socketId}`);
  await new Promise((done) => { socket.onopen = done; socket.onerror = () => fail("no socket"); });
  const ask = (input) => new Promise((done) => {
    const request = JSON.stringify(input);
    const quiet = setTimeout(() => done([]), 10_000);
    socket.addEventListener("message", ({ data }) => {
      const message = JSON.parse(data);
      if (message.type === "synchronizer.output" && message.id === request) { clearTimeout(quiet); done(message.items.map((item) => item.data)); }
    });
    socket.send(JSON.stringify({ type: "synchronizer.input", id: request, userId: user, input, cursor: "0" }));
  });
  const nodes = {};
  for (const { nodeId: rootId } of await ask({ type: "collaborations" }))
    for (const { nodeId, data } of await ask({ type: "node.updates", rootId }))
      Y.applyUpdate((nodes[nodeId] ??= new Y.Doc()), Buffer.from(data, "base64"));
  socket.close();
  return Object.entries(nodes).map(([node, doc]) => ({ id: node, ...doc.getMap("object").toJSON() }));
};

if (mode === "seed") {
  const space = await create("sp", { type: "space", name: "Kept space", collaborators: { [user]: "admin" }, visibility: "private" });
  const channel = await create("ch", { type: "channel", name: "Kept channel", parentId: space });
  const message = id("ms");
  const block = id("bl");
  await create("ms", { type: "message", subtype: "standard", parentId: channel, content: { [block]: { id: block, type: "paragraph", parentId: message, index: "a0", content: [{ type: "text", text: "Kept text" }] } } }, message);
  const file = await create("fi", { type: "file", subtype: "other", parentId: message, name: "kept.txt", originalName: "kept.txt", mimeType: "text/plain", extension: ".txt", size: 9, version: id("ve"), status: 0 });
  const upload = `workspaces/${workspace.id}/files/${file}/tus`;
  const headers = { "Tus-Resumable": "1.0.0" };
  await api(upload, { method: "POST", headers: { ...headers, "Upload-Length": "9" } });
  await api(upload, { method: "PATCH", headers: { ...headers, "Upload-Offset": "0", "Content-Type": "application/offset+octet-stream" }, body: "Kept file" });
} else {
  const nodes = await sync();
  const channel = nodes.find(({ type, name }) => type === "channel" && name === "Kept channel") ?? fail("the channel is gone");
  const message = nodes.find(({ type, parentId }) => type === "message" && parentId === channel.id) ?? fail("the message is gone");
  if (Object.values(message.content)[0].content[0].text !== "Kept text") fail(`the message lost its text: ${JSON.stringify(message)}`);
  const file = nodes.find(({ type, parentId }) => type === "file" && parentId === message.id) ?? fail("the message lost its file");
  const kept = await api(`workspaces/${workspace.id}/files/${file.id}`).then((answer) => answer.text(), (error) => fail(`the file is gone: ${error.message}`));
  if (kept !== "Kept file") fail(`the file is another one: ${kept}`);
}
process.exit(0);
JS
