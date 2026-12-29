#!/bin/sh
# The first administrator, a community, and a message with a file in it.
set -eu
url=$2
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Host: app.deplo.test" -H "X-Forwarded-Proto: https" -H "X-Forwarded-For: 203.0.113.7" -H "Origin: https://app.deplo.test" \
    -H "User-Agent: Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0" -H "Authorization: ${token:-}" "$url/api/v1/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
# account <path> <body>: the app first asks for a sum that takes a browser a moment, and gives the token for its result.
account() {
  answer=$(json "$1" --data "$2" 2>/dev/null) || answer=$(json "$1" --data "$2" -H "X-Captcha-Token: $(echo "$answer" | node -e '
    const { pbkdf2Sync } = require("node:crypto");
    const { altcha_challenge: challenge } = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
    const { nonce, salt, cost, keyLength, keyPrefix } = challenge.parameters;
    const text = Buffer.concat([Buffer.from(nonce, "hex"), Buffer.alloc(4)]);
    for (let counter = 0; ; counter++) {
      text.writeUInt32BE(counter, text.length - 4);
      const derivedKey = pbkdf2Sync(text, Buffer.from(salt, "hex"), cost, keyLength, "sha256").toString("hex");
      if (!derivedKey.startsWith(keyPrefix)) continue;
      console.log(Buffer.from(JSON.stringify({ challenge, solution: { counter, derivedKey } })).toString("base64"));
      break;
    }')") || { echo "$1: $answer" >&2; return 1; }
  token=$(echo "$answer" | jq -re .token)
}
# The page answers before the API does.
for _ in $(seq 90); do
  api _health >/dev/null 2>&1 && break
  sleep 2
done
# Like the page when it opens: only then may an account write.
open_session() {
  gateway=$(curl -fsS -m 30 -H "Host: app.deplo.test" -H "X-Forwarded-Proto: https" "$url/.well-known/fluxer" | jq -re .endpoints.gateway)
  node - "ws://${url#*://}/$(echo "${gateway#*://}" | cut -s -d / -f 2-)?v=1&encoding=json" "$token" <<'JS'
const [address, token] = process.argv.slice(2);
const fail = (why) => { console.error(`no session at ${address}: ${why}`); process.exit(1); };
setTimeout(() => fail("no answer"), 30_000);
const socket = new WebSocket(address, { headers: { Origin: "https://app.deplo.test", "X-Forwarded-Proto": "https", "X-Forwarded-For": "203.0.113.7" } });
socket.onerror = ({ message }) => fail(message);
socket.onclose = ({ code, reason }) => fail(`${code} ${reason}`);
socket.onmessage = ({ data }) => {
  const { op, t } = JSON.parse(data);
  if (op === 10) socket.send(JSON.stringify({ op: 2, d: { token, properties: { os: "Linux", browser: "Firefox", device: "desktop" } } }));
  if (t === "READY") process.exit(0);
};
JS
}
case $1 in
seed)
  setup=$(docker exec "$3-fluxer-1" printenv FLUXER_SETUP_TOKEN)
  json instance/setup/account-identity -o /dev/null -X PUT --data "{\"mode\": \"username\", \"setup_token\": \"$setup\"}"
  account auth/register "{\"username\": \"keeper\", \"global_name\": \"Kept keeper\", \"password\": \"Kept-by-Deplo-2026\", \"date_of_birth\": \"1990-01-02\", \"consent\": true, \"setup_token\": \"$setup\"}"
  open_session
  guild=$(json guilds --data '{"name": "Kept community"}' | jq -re .id)
  channel=$(api "guilds/$guild/channels" | jq -re '[.[] | select(.type == 0)][0].id')
  answer=$(api "channels/$channel/messages" -F 'payload_json={"content": "Kept text"}' -F "files[0]=Kept file;filename=kept.txt;type=text/plain") || { echo "cannot send the message: $answer" >&2; exit 1; }
  ;;
verify)
  account auth/login '{"login": "keeper", "password": "Kept-by-Deplo-2026"}' || { echo "cannot log in" >&2; exit 1; }
  guild=$(api users/@me/guilds | jq -re '.[] | select(.name == "Kept community") | .id') || { echo "the community is gone" >&2; exit 1; }
  channel=$(api "guilds/$guild/channels" | jq -re '[.[] | select(.type == 0)][0].id') || { echo "the channel is gone" >&2; exit 1; }
  message=$(api "channels/$channel/messages" | jq -ce '.[] | select(.content == "Kept text")') || { echo "the message is gone" >&2; exit 1; }
  file=$(printf '%s' "$message" | jq -re '.attachments[0].url') || { echo "the message lost its file" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -H "Host: app.deplo.test" -H "X-Forwarded-Proto: https" "$url/${file#https://*/}")" = "Kept file" ] || { echo "the file is gone: $file" >&2; exit 1; }
  ;;
esac
