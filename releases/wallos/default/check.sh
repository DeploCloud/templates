#!/bin/sh
# An account, a subscription with its logo and note, the token of a notification bot and the key of an AI provider, through the app's own pages.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/$path" "$@"
}
api() { curl -fsS -m 60 "$url/api/$1" --data-urlencode "api_key=$key"; }
login() {
  web login.php -o /dev/null --data-urlencode username=keeper --data-urlencode password=Kept-by-Deplo-2026
  key=$(web profile.php | grep -o 'name="apikey" value="[0-9a-f]\{64\}"' | cut -d '"' -f 4)
  [ -n "$key" ] || { echo "cannot log in" >&2; exit 1; }
}
touch "$work/jar"
case $1 in
seed)
  web registration.php -o /dev/null -d username=keeper -d firstname=Keeper -d lastname=Kept -d email=keeper@example.com -d password=Kept-by-Deplo-2026 \
    -d confirm_password=Kept-by-Deplo-2026 -d main_currency=EUR -d language=en
  login
  csrf=$(web profile.php | grep -o 'csrfToken = "[0-9a-f]*"' | cut -d '"' -f 2)
  python3 -c 'import struct, sys, zlib
chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 40, 40, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress((b"\0" + b"\x14\x78\xc8" * 40) * 40)) + chunk(b"IEND", b""))' "$work/kept.png"
  first() { api "$1" | jq -re "$2"; }
  web endpoints/subscription/add.php -H "X-CSRF-Token: $csrf" -F "name=Kept subscription" -F price=12.5 -F "currency_id=$(first currencies/get_currencies.php '.currencies[] | select(.code == "EUR") | .id')" \
    -F frequency=1 -F cycle=3 -F next_payment=2099-01-31 -F start_date=2026-01-31 -F auto_renew=1 -F "payment_method_id=$(first payment_methods/get_payment_methods.php '.payment_methods[0].id')" \
    -F "payer_user_id=$(first household/get_household.php '.household[0].id')" -F "category_id=$(first categories/get_categories.php '.categories[0].id')" -F "notes=Kept text" -F url= -F logo-url= \
    -F notify_days_before=0 -F replacement_subscription_id=0 -F "logo=@$work/kept.png;type=image/png" | jq -e '.status == "Success" and (has("logo_warning") | not)' >/dev/null
  web endpoints/notifications/savetelegramnotifications.php -H "X-CSRF-Token: $csrf" -H "Content-Type: application/json" --data '{"enabled": 0, "bot_token": "kept-secret", "chat_id": "2026"}' |
    jq -e .success >/dev/null
  # Version 5 takes one provider, version 6 a list.
  web endpoints/ai/save_settings.php -H "X-CSRF-Token: $csrf" -H "Content-Type: application/json" --data '{"ai_enabled": false, "ai_type": "chatgpt", "api_key": "kept-ai-key", "model": "kept-model",
    "active_provider": 0, "providers": [{"ai_type": "chatgpt", "api_key": "kept-ai-key", "model": "kept-model"}]}' | jq -e .success >/dev/null
  ;;
verify)
  login
  kept=$(api subscriptions/get_subscriptions.php | jq -ce '.subscriptions[] | select(.name == "Kept subscription")') || { echo "the subscription is gone" >&2; exit 1; }
  printf '%s' "$kept" | jq -e '.price == 12.5 and .notes == "Kept text" and .next_payment == "2099-01-31"' >/dev/null || { echo "the subscription changed: $kept" >&2; exit 1; }
  web "images/uploads/logos/$(printf '%s' "$kept" | jq -r .logo)" -o "$work/logo"
  python3 -c 'import sys
sys.exit(open(sys.argv[1], "rb").read(8) != b"\x89PNG\r\n\x1a\n")' "$work/logo" || { echo "its logo is gone" >&2; exit 1; }
  web settings.php | grep -A 2 'id="telegrambottoken"' | grep -q 'value="kept-secret"' || { echo "the bot token is gone" >&2; exit 1; }
  web settings.php | grep -q 'value="kept-ai-key"' || { echo "the AI key is gone" >&2; exit 1; }
  ;;
esac
