#!/bin/sh
# An administrator's account with a document and an uploaded file, all encrypted by the app's own client code.
set -eu
docker exec -i "$3-cryptpad-1" node - "$1" <<'JS'
const { scryptSync } = require("node:crypto");
const { promisify } = require("node:util");
const Nacl = require("tweetnacl/nacl-fast");
const Crypto = require("chainpad-crypto");
const Netflux = require("netflux-websocket");
const Util = require("/cryptpad/src/common/common-util");
const Hash = require("/cryptpad/src/common/common-hash");
const Rpc = require("/cryptpad/src/common/rpc");
const Pinpad = require("/cryptpad/src/common/pinpad");
const Block = require("/cryptpad/src/common/outer/login-block");
const command = require("/cryptpad/src/common/outer/http-command");

const url = "http://localhost:3000";
const text = "Kept document";
const file = "Kept file";
const fail = (reason) => {
  console.error(reason);
  process.exit(1);
};
const connect = () => Netflux.connect("ws://localhost:3000/cryptpad_websocket");

async function open(network, secret) {
  const channel = await network.join(secret.channel);
  network.historyKeeper = channel.members.find((member) => member.length === 16);
  const crypto = Crypto.createEncryptor(secret.keys);
  const messages = [];
  await new Promise((resolve, reject) => {
    network.on("message", (raw) => {
      const message = JSON.parse(raw);
      if (message.channel === secret.channel && message.error) reject(new Error(message.error));
      if (message.channel === secret.channel && message.state === 1) resolve();
      if (Array.isArray(message) && message[3] === secret.channel) messages.push(crypto.decrypt(message[4], secret.keys.validateKey));
    });
    network.sendto(network.historyKeeper, JSON.stringify(["GET_HISTORY", secret.channel, { metadata: { validateKey: secret.keys.validateKey } }]));
  });
  return { messages, write: (message) => channel.bcast(crypto.encrypt(message)) };
}

async function seed(blockKeys) {
  const pair = Nacl.sign.keyPair();
  const account = {
    edPublic: Util.encodeBase64(pair.publicKey),
    edPrivate: Util.encodeBase64(pair.secretKey),
    pad: Hash.createRandomHash("pad"),
    file: Hash.createRandomHash("file"),
  };
  await promisify(Block.writeLoginBlock)({ content: account, blockKeys });

  const network = await connect();
  const pad = Hash.getSecrets("pad", account.pad);
  await (await open(network, pad)).write(text);

  const rpc = await promisify(Pinpad.create)(network, account);
  const blob = Hash.getSecrets("file", account.file);
  const nonce = Nacl.randomBytes(24);
  const box = Buffer.concat([nonce, Nacl.secretbox(Buffer.from(file), nonce, blob.keys.cryptKey)]);
  await promisify(rpc.uploadStatus)({ id: blob.channel, size: box.length });
  const { cookie } = await promisify(command)(pair, { command: "UPLOAD_COOKIE", id: blob.channel });
  const answer = await fetch(`${url}/upload-blob/${blob.channel.slice(0, 2)}/${blob.channel}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ chunk: box.toString("base64"), sig: Util.encodeBase64(Nacl.sign(Util.decodeUTF8(cookie), pair.secretKey)), edPublic: account.edPublic }),
  });
  const { error } = await answer.json();
  if (error) throw new Error(`upload: ${error}`);
  await promisify(rpc.ownedUploadComplete)(blob.channel);
  await promisify(rpc.pin)([pad.channel, blob.channel]);

  const anonymous = await promisify(Rpc.createAnonymous)(network);
  await promisify(anonymous.send)("ADD_FIRST_ADMIN", { token: process.env.CPAD_INSTALL_TOKEN, edPublic: account.edPublic });
}

async function verify(blockKeys) {
  const answer = await fetch(Block.getBlockUrl(blockKeys));
  if (!answer.ok) fail(`cannot log in: the account answers ${answer.status}`);
  const account = Block.decrypt(new Uint8Array(await answer.arrayBuffer()), blockKeys);

  const network = await connect();
  const { messages } = await open(network, Hash.getSecrets("pad", account.pad));
  if (!messages.includes(text)) fail("the document is gone");

  const { channel, keys } = Hash.getSecrets("file", account.file);
  const stored = await fetch(`${url}/blob/${channel.slice(0, 2)}/${channel}`);
  if (!stored.ok) fail(`the file is gone: ${stored.status}`);
  const box = new Uint8Array(await stored.arrayBuffer());
  const content = Nacl.secretbox.open(box.subarray(24), box.subarray(0, 24), keys.cryptKey);
  if (!content || Buffer.from(content).toString() !== file) fail("the file has changed");

  const rpc = await promisify(Pinpad.create)(network, account);
  if (!((await promisify(rpc.getFileListSize)()) > box.length)) fail("the account forgot what it stores");
  await promisify(rpc.adminRpc)({ cmd: "INSTANCE_STATUS" }).catch((error) => fail(`the account is no administrator any more: ${error}`));
}

setTimeout(() => fail("no answer in 90 seconds"), 90000);
Block.setCustomize({ ApiConfig: { httpUnsafeOrigin: url } });
const blockKeys = Block.genkeys(new Uint8Array(scryptSync("Kept-by-Deplo-2026", "keeper", 64)));
({ seed, verify })[process.argv[2]](blockKeys).then(() => process.exit(0), (error) => fail(error?.message || JSON.stringify(error)));
JS
