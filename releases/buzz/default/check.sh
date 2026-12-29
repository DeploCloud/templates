#!/bin/sh
# A channel with a message and an uploaded picture, sent by the owner with signed events, the way the Buzz app does.
set -eu
key=d41b2ecbfc74f16615e4591dbb8843e3a459a5ee00260da619ccb1f1e4cf6a67
[ "$1" != inputs ] || { echo "RELAY_OWNER_PUBKEY=npub16sdjajluwnckv90ytywmhzzruwj9nf0wqqnqmfseejclrex0dfns4r0lsr"; exit; }
url=$2
host=app.example.com
channel=2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01
file=$(mktemp)
trap 'rm -f "$file"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$file"
hash=$(sha256sum "$file" | cut -d ' ' -f 1)
# sign <kind> <tags> <content>: an event of the owner, whose private key is made from a text (BIP 340).
sign() {
  python3 - "$@" <<'PY'
import hashlib, json, sys, time
P, N = 2**256 - 2**32 - 977, 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
G = 0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798, 0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8
def add(a, b):
    if a is None:
        return b
    slope = (3 * a[0] ** 2 * pow(2 * a[1], -1, P) if a == b else (b[1] - a[1]) * pow(b[0] - a[0], -1, P)) % P
    x = (slope ** 2 - a[0] - b[0]) % P
    return x, (slope * (a[0] - x) - a[1]) % P
def point(k):
    r, q = None, G
    while k:
        r, q, k = add(r, q) if k & 1 else r, add(q, q), k >> 1
    return r
def tagged(tag, data):
    t = hashlib.sha256(tag.encode()).digest()
    return hashlib.sha256(t + t + data).digest()
raw = lambda n: n.to_bytes(32, "big")
number = lambda b: int.from_bytes(b, "big")
secret = number(hashlib.sha256(b"Kept by Deplo").digest())
x, y = point(secret)
secret = secret if y % 2 == 0 else N - secret
event = {"pubkey": raw(x).hex(), "created_at": int(time.time()), "kind": int(sys.argv[1]), "tags": json.loads(sys.argv[2]), "content": sys.argv[3]}
message = hashlib.sha256(json.dumps([0, *event.values()], separators=(",", ":")).encode()).digest()
nonce = number(tagged("BIP0340/nonce", raw(secret ^ number(tagged("BIP0340/aux", bytes(32)))) + raw(x) + message)) % N
rx, ry = point(nonce)
nonce = nonce if ry % 2 == 0 else N - nonce
challenge = number(tagged("BIP0340/challenge", raw(rx) + raw(x) + message)) % N
print(json.dumps({**event, "id": message.hex(), "sig": (raw(rx) + raw((nonce + challenge * secret) % N)).hex()}))
PY
}
api() {
  proof=$(sign 27235 "[[\"u\", \"https://$host/$1\"], [\"method\", \"POST\"], [\"payload\", \"$(printf '%s' "$2" | sha256sum | cut -d ' ' -f 1)\"], [\"nonce\", \"$(openssl rand -hex 8)\"]]" "" | base64 -w 0)
  curl -fsS -m 30 -H "Host: $host" -H "Authorization: Nostr $proof" -H "Content-Type: application/json" "$url/$1" --data-raw "$2"
}
send() { api events "$(sign "$@")" | jq -e .accepted >/dev/null || { echo "the event $1 is refused" >&2; exit 1; }; }
media() {
  proof=$(sign 24242 "[[\"t\", \"$1\"], [\"x\", \"$hash\"], [\"expiration\", \"$(($(date +%s) + 300))\"], [\"server\", \"$host\"]]" "Kept picture" | base64 -w 0)
  shift
  curl -fsS -m 30 -H "Host: $host" -H "Authorization: Nostr $proof" "$@"
}
case $1 in
seed)
  send 9007 "[[\"h\", \"$channel\"], [\"name\", \"kept-channel\"], [\"visibility\", \"open\"], [\"channel_type\", \"stream\"], [\"about\", \"Kept text\"]]" ""
  send 9 "[[\"h\", \"$channel\"]]" "Kept message"
  media upload -T "$file" -H "Content-Type: image/png" -H "X-SHA-256: $hash" "$url/upload" | jq -e --arg hash "$hash" '.sha256 == $hash' >/dev/null
  ;;
verify)
  api query "[{\"kinds\": [39000], \"#d\": [\"$channel\"]}]" | grep -q "kept-channel" || { echo "the channel is gone" >&2; exit 1; }
  api query "[{\"kinds\": [9], \"#h\": [\"$channel\"]}]" | jq -e --arg key "$key" 'any(.[]; .content == "Kept message" and .pubkey == $key)' >/dev/null || { echo "the message is gone" >&2; exit 1; }
  media get "$url/media/$hash.png" | cmp -s - "$file" || { echo "the picture is gone" >&2; exit 1; }
  ;;
esac
