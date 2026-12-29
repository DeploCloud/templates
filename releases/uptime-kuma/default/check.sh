#!/bin/sh
# A user, a push monitor and one heartbeat of its history, through the app's own socket API.
set -eu
docker exec -i "$3-uptime-kuma-1" node - "$1" <<'JS'
const { io } = require("/app/node_modules/socket.io-client");
const base = "http://127.0.0.1:3001";
const user = ["keeper", "Kept-by-Deplo-2026"];
const token = "k3ptByDepl0k3ptByDepl0k3ptByDepl";
const fail = (why) => {
  console.error(why);
  process.exit(1);
};
const expect = (value, why) => value || fail(why);
setTimeout(() => fail("timed out"), 120_000);

async function seed() {
  const choice = await fetch(`${base}/setup-database`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ dbConfig: { type: "sqlite" } }),
  });
  expect(choice.ok, `setup-database answered ${choice.status}`);
  const socket = io(base);
  const call = (name, ...values) => new Promise((done) => socket.emit(name, ...values, done));
  expect((await call("setup", ...user)).ok, "cannot create the user");
  expect((await call("login", { username: user[0], password: user[1] })).ok, "cannot log in");
  const monitor = await call("add", {
    type: "push", name: "Kept monitor", pushToken: token, interval: 3600, retryInterval: 3600, maxretries: 0,
    accepted_statuscodes: ["200-299"], notificationIDList: {}, conditions: [],
  });
  expect(monitor.ok, `cannot add a monitor: ${monitor.msg}`);
  const beat = await (await fetch(`${base}/api/push/${token}?status=up&msg=kept`)).json();
  expect(beat.ok, `the monitor refused a heartbeat: ${beat.msg}`);
}

async function verify() {
  const socket = io(base, { reconnection: false });
  socket.on("connect_error", (error) => fail(`no socket: ${error.message}`));
  const call = (name, ...values) => new Promise((done) => socket.emit(name, ...values, done));
  const list = new Promise((done) => socket.on("monitorList", done));
  const login = await call("login", { username: user[0], password: user[1] });
  expect(login.ok, `cannot log in: ${login.msg}`);
  const monitor = Object.values(await list).find(({ name }) => name === "Kept monitor");
  expect(monitor?.pushToken === token && monitor.active, "the monitor is gone");
  const { data } = await call("getMonitorBeats", monitor.id, 24);
  expect(data?.some(({ msg, status }) => msg === "kept" && status === 1), "its history is gone");
  const beat = await (await fetch(`${base}/api/push/${token}?status=up&msg=again`)).json();
  expect(beat.ok, "the monitor no longer takes heartbeats");
}

(process.argv[2] === "seed" ? seed() : verify()).then(() => process.exit(0), (error) => fail(error.stack));
JS
