#!/bin/sh
# A user, a key for its devices and the access rules, through the app's own command line, and the dashboard that shows them.
set -eu
url=$2
hs() { docker exec -i "$project-headscale-1" headscale "$@"; }
project=$3
case $1 in
seed)
  hs users create keeper --display-name Keeper --email keeper@example.com >/dev/null
  id=$(hs users list -o json | jq -re '.[] | select(.name == "keeper") | .id')
  hs preauthkeys create --user "$id" --reusable --expiration 8760h --tags tag:kept -o json >/dev/null
  echo '{"tagOwners": {"tag:kept": ["keeper@"]}, "acls": [{"action": "accept", "src": ["keeper@"], "dst": ["tag:kept:22"]}]}' | hs policy set -f /dev/stdin >/dev/null
  ;;
verify)
  hs users list -o json | jq -e 'any(.[]?; .name == "keeper" and .email == "keeper@example.com")' >/dev/null || { echo "the user is gone" >&2; exit 1; }
  hs preauthkeys list -o json | jq -e 'any(.[]?; .reusable and .acl_tags == ["tag:kept"])' >/dev/null || { echo "the key is gone" >&2; exit 1; }
  hs policy get | grep -q "tag:kept:22" || { echo "the access rules are gone" >&2; exit 1; }
  jar=$(mktemp)
  trap 'rm -f "$jar"' EXIT
  key=$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$project-headscale-1" | sed -n 's/^HEADSCALE_API_KEY=//p')
  curl -sS -m 30 -o /dev/null -c "$jar" -H "Origin: $url" --data-urlencode "api_key=$key" "$url/admin/login"
  curl -fsS -m 30 -b "$jar" "$url/admin/users" | grep -q "keeper@example.com" || { echo "the dashboard does not show the user" >&2; exit 1; }
  ;;
esac
