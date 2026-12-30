#!/bin/sh
# It keeps nothing: it answers a request with what was sent, the status asked for, and the page that lists it all.
set -eu
url=$2
curl -fsS -m 30 "$url/anything/kept?by=keeper" -H "X-Kept: Kept header" -H "Content-Type: application/json" --data '{"kept": "Kept text"}' |
  jq -e '.method == "POST" and .args.by == "keeper" and .headers["X-Kept"] == "Kept header" and .json.kept == "Kept text"' >/dev/null ||
  { echo "it does not send the request back" >&2; exit 1; }
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/status/418")" = 418 ] || { echo "it does not answer the status asked for" >&2; exit 1; }
curl -fsS -m 30 -u keeper:Kept-by-Deplo-2026 "$url/basic-auth/keeper/Kept-by-Deplo-2026" | jq -e '.authenticated and .user == "keeper"' >/dev/null || { echo "its sign-in challenge does not work" >&2; exit 1; }
curl -fsS -m 30 "$url/" | grep -q "<title>httpbin" || { echo "the page is not the app's" >&2; exit 1; }
curl -fsS -m 30 "$url/spec.json" | jq -e '.paths["/anything"]' >/dev/null || { echo "the page has no endpoints to show" >&2; exit 1; }
