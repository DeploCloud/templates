#!/bin/sh
# A Steam account that is switched off, a game key waiting for it and its authenticator, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-archisteamfarm-1" printenv ASF_IPC_PASSWORD)
secret=S2VwdCBieSBEZXBsbyBrZXB0IGI=
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authentication: $password" -H "Content-Type: application/json" "$url/Api/$path" "$@"
}
case $1 in
seed)
  api Bot/kept --data '{"BotConfig": {"Enabled": false, "SteamLogin": "keeper", "SteamPassword": "Kept-by-Deplo-2026", "GamesPlayedWhileIdle": [440]}}' >/dev/null
  # It notices the new account a moment later.
  for _ in $(seq 30); do
    api Bot/kept 2>/dev/null | jq -e .Result.kept >/dev/null && break
    sleep 1
  done
  api Bot/kept/GamesToRedeemInBackground --data '{"GamesToRedeemInBackground": {"KEPT1-KEPT2-KEPT3": "Kept game"}}' >/dev/null
  api Bot/kept/TwoFactorAuthentication --data "{\"shared_secret\": \"$secret\", \"identity_secret\": \"$secret\"}" | jq -e .Result.kept.Success >/dev/null
  ;;
verify)
  bot=$(api Bot/kept | jq -ce .Result.kept) || { echo "the account is gone" >&2; exit 1; }
  echo "$bot" | jq -e '.BotConfig.GamesPlayedWhileIdle == [440] and .GamesToRedeemInBackgroundCount == 1' >/dev/null || { echo "the account lost its settings or its key: $bot" >&2; exit 1; }
  # The code Steam would ask for, made here from the same secret.
  code=$(api Bot/kept/TwoFactorAuthentication/Token | jq -r .Result.kept.Result)
  python3 - "$secret" "$code" <<'PY' || { echo "the authenticator is another one: $code" >&2; exit 1; }
import base64, hashlib, hmac, struct, sys, time
def code(step):
    digest = hmac.new(base64.b64decode(sys.argv[1]), struct.pack(">Q", step), hashlib.sha1).digest()
    number = struct.unpack(">I", digest[digest[19] & 15:][:4])[0] & 0x7FFFFFFF
    letters = "23456789BCDFGHJKMNPQRTVWXY"
    return "".join(letters[number // 26**place % 26] for place in range(5))
now = int(time.time()) // 30
sys.exit(sys.argv[2] not in [code(now + shift) for shift in (-1, 0, 1)])
PY
  ;;
esac
