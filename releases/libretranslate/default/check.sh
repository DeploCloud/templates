#!/bin/sh
# An API key made with the app's own command, and a language added to the ones it came with, downloaded from where the app gets them.
set -eu
url=$2
app=$3-libretranslate-1
python() { docker exec -i "$app" ./venv/bin/python "$@"; }
translate() { curl -fsS -m 90 "$url/translate" -H "Content-Type: application/json" --data "{\"q\": \"The house is red.\", \"source\": \"en\", \"target\": \"$1\"}" | jq -re .translatedText; }
for _ in $(seq 30); do
  translate it >/dev/null 2>&1 && break
  sleep 3
done
translate it | grep -qi "ross" || { echo "it does not translate" >&2; exit 1; }
case $1 in
seed)
  docker exec "$app" touch db/api_keys.db
  docker exec "$app" ltmanage keys add 42 --key kept-secret >/dev/null
  python - >&2 <<'PY'
from argostranslate import package
package.update_package_index()
next(one for one in package.get_available_packages() if (one.from_code, one.to_code) == ("en", "sv")).install()
PY
  ;;
verify)
  docker exec "$app" ltmanage keys | grep -q '^kept-secret: 42$' || { echo "the API key is gone" >&2; exit 1; }
  text=$(python -c 'from argostranslate import translate
print(translate.translate("The house is red.", "en", "sv"))') || { echo "the added language is gone" >&2; exit 1; }
  echo "$text" | grep -qi "huset" || { echo "the added language does not translate: $text" >&2; exit 1; }
  ;;
esac
