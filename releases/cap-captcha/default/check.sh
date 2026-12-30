#!/bin/sh
# A site key with a challenge solved on it, the way a visitor's browser does it. The key's name holds its secret,
# which the site needs to check its visitors. And a list with an address in it.
set -eu
url=$2
password=$(docker exec "$3-cap-captcha-1" printenv ADMIN_KEY)
login=$(curl -fsS -m 30 "$url/auth/login" --json "{\"admin_key\": \"$password\"}") || { echo "cannot log in" >&2; exit 1; }
token=$(printf '%s' "$login" | jq -r '{token: .session_token, hash: .hashed_token} | @base64')
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer $token" "$url/server/$path" "$@"
}
site() { api keys | jq -re '.[] | select(.name | startswith("Kept sk-")) | "\(.siteKey) \(.name[5:])"'; }
# A visitor's solved challenge, checked by the site.
visit() {
  node -e '
const { createHash } = require("node:crypto");
const [url, key, secret] = process.argv.slice(1);
const post = async (path, body) => {
  const answer = await fetch(`${url}/${key}/${path}`, { method: "POST", headers: { "Content-Type": "application/json", "User-Agent": "Mozilla/5.0 Chrome/140.0" }, body: JSON.stringify(body) });
  const text = await answer.text();
  if (!answer.ok) throw new Error(`${path} answers ${answer.status}: ${text}`);
  return JSON.parse(text);
};
const seeded = (seed, length) => {
  let state = 2166136261, text = "";
  for (const char of seed) {
    state ^= char.charCodeAt(0);
    state += (state << 1) + (state << 4) + (state << 7) + (state << 8) + (state << 24);
  }
  state >>>= 0;
  while (text.length < length) {
    state ^= state << 13;
    state ^= state >>> 17;
    state ^= state << 5;
    state >>>= 0;
    text += state.toString(16).padStart(8, "0");
  }
  return text.slice(0, length);
};
(async () => {
  const { challenge: { c, s, d }, token } = await post("challenge", {});
  const solutions = Array.from({ length: c }, (_, i) => {
    const salt = seeded(`${token}${i + 1}`, s), target = seeded(`${token}${i + 1}d`, d);
    let nonce = 0;
    while (!createHash("sha256").update(salt + nonce).digest("hex").startsWith(target)) nonce++;
    return nonce;
  });
  const solved = await post("redeem", { token, solutions });
  const verdict = await post("siteverify", { secret, response: solved.token });
  if (!verdict.success) throw new Error(JSON.stringify(verdict));
})().catch((error) => { console.error(error.message); process.exit(1); });' "$url" "$1" "$2"
}
case $1 in
seed)
  site=$(api keys --json '{"name": "Kept", "instrumentation": false, "protocol": "sha256-pow"}')
  key=$(printf '%s' "$site" | jq -re .siteKey)
  secret=$(printf '%s' "$site" | jq -re .secretKey)
  api "keys/$key/config" -X PUT --json "{\"name\": \"Kept $secret\"}" >/dev/null
  api lists --json '{"name": "Kept list", "kind": "ip", "items": [{"kind": "ip", "value": "203.0.113.9"}]}' >/dev/null
  visit "$key" "$secret"
  for _ in $(seq 30); do
    [ "$(api "keys/$key?chartDuration=alltime" | jq .stats.verified)" != 1 ] || exit 0
    sleep 1
  done
  echo "the solved challenge is not counted: $(api "keys/$key?chartDuration=alltime")" >&2
  exit 1
  ;;
verify)
  site=$(site) || { echo "the site key is gone" >&2; exit 1; }
  key=${site% *}
  solved=$(api "keys/$key?chartDuration=alltime" | jq .stats.verified)
  [ "$solved" -ge 1 ] || { echo "its statistics are gone" >&2; exit 1; }
  # Lists belong to a project since 4.2.0, which moves them a moment after its start.
  for _ in $(seq 20); do
    list=$(api "lists?project=$key" | jq -re '.[] | select(.name == "Kept list") | .id') && break
    sleep 3
  done
  [ -n "$list" ] || { echo "the list is gone" >&2; exit 1; }
  api "lists/$list" | grep -q "203.0.113.9" || { echo "the list lost its address" >&2; exit 1; }
  visit "$key" "${site#* }" || { echo "the site can no longer check its visitors" >&2; exit 1; }
  ;;
esac
