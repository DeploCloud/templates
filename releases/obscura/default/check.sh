#!/bin/sh
# A site's login cookie, kept by the browser, through the protocol the app speaks.
set -eu
token=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$3-obscura-1" | sed -n 's/^OBSCURA_CDP_TOKEN=//p')
# It refuses a Host with another port, which the WebSocket of node cannot change: hence the handshake by hand.
cdp() {
  TOKEN=$token node - "$2" "$1" "$3" <<'JS'
const [url, method, params] = process.argv.slice(2);
const request = require("http").get(`${url}/devtools/browser`, { headers: {
  Host: "127.0.0.1", Authorization: `Bearer ${process.env.TOKEN}`, Connection: "Upgrade", Upgrade: "websocket",
  "Sec-WebSocket-Version": "13", "Sec-WebSocket-Key": "S2VwdCBieSBEZXBsbyE4Ng==",
} });
const fail = (why) => { console.error(why); process.exit(1); };
setTimeout(() => fail("no answer"), 20000).unref();
request.on("error", (error) => fail(error.message));
request.on("response", (answer) => fail(`refused: ${answer.statusCode}`));
request.on("upgrade", (answer, socket, head) => {
  const text = Buffer.from(JSON.stringify({ id: 1, method, params: JSON.parse(params) }));
  socket.write(Buffer.concat([Buffer.from([0x81, 0xfe, text.length >> 8, text.length & 255, 0, 0, 0, 0]), text]));
  let data = head;
  const read = () => {
    while (data.length > 1) {
      const short = data[1] & 127;
      const start = short === 126 ? 4 : short === 127 ? 10 : 2;
      if (data.length < start) return;
      const size = short === 126 ? data.readUInt16BE(2) : short === 127 ? Number(data.readBigUInt64BE(2)) : short;
      if (data.length < start + size) return;
      const message = data.subarray(start, start + size).toString();
      data = data.subarray(start + size);
      if (!message.includes('"id":1')) continue;
      console.log(message);
      socket.end(Buffer.from([0x88, 0x80, 0, 0, 0, 0]));
      setTimeout(() => process.exit(0), 500);
    }
  };
  socket.on("data", (more) => { data = Buffer.concat([data, more]); read(); });
  read();
});
JS
}
case $1 in
seed)
  expires=$(($(date +%s) + 31536000))
  cdp Network.setCookie "$2" "{\"name\": \"kept\", \"value\": \"Kept-by-Deplo-2026\", \"domain\": \"example.com\", \"path\": \"/\", \"expires\": $expires}" | jq -e .result.success >/dev/null
  ;;
verify)
  curl -fsS -m 30 -H "Host: 127.0.0.1" -H "Authorization: Bearer $token" "$2/json/version" | jq -e .webSocketDebuggerUrl >/dev/null || { echo "it refuses its own token" >&2; exit 1; }
  # A connection sees the cookies there were when the app started: the command line reads those kept now.
  docker exec "$3-obscura-1" /obscura --storage-dir /home/nonroot fetch about:blank --quiet --dump cookies |
    jq -e 'any(.[]; .name == "kept" and .value == "Kept-by-Deplo-2026")' >/dev/null || { echo "the cookie is gone" >&2; exit 1; }
  ;;
esac
