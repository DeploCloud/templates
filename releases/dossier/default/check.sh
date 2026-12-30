#!/bin/sh
# A skill in the career profile and the AI key, brought in with the app's own import, which also writes a backup.
set -eu
url=$2
password=$(docker exec "$3-dossier-1" printenv DOSSIER_LOGIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url$path" "$@"
}
# The sign-in form as a browser without scripts sends it.
web /login | python3 -c '
import sys, json
from html.parser import HTMLParser
class Form(HTMLParser):
    def handle_starttag(self, tag, attributes):
        field = dict(attributes)
        if tag == "input" and field.get("type") == "hidden":
            print("form-string = " + json.dumps(field["name"] + "=" + (field.get("value") or "")))
Form().feed(sys.stdin.read())' >"$work/form"
web /login -o /dev/null -K "$work/form" --form-string "password=$password"
web /api/session >/dev/null || { echo "cannot log in" >&2; exit 1; }
web "/api/export?apiKey=1" >"$work/export.json"
case $1 in
seed)
  jq '.apiKey = "Kept-by-Deplo-2026" | .profile.skills += [{id: "keptskill", name: "Kept skill", sort: 0, group: "", createdAt: .exportedAt}]' "$work/export.json" >"$work/import.json"
  web /api/import -H "Origin: $url" -H "Content-Type: application/json" --data-binary "@$work/import.json" >/dev/null
  ;;
verify)
  jq -e 'any(.profile.skills[]; .name == "Kept skill")' "$work/export.json" >/dev/null || { echo "the skill is gone" >&2; exit 1; }
  jq -e '.apiKey == "Kept-by-Deplo-2026"' "$work/export.json" >/dev/null || { echo "the AI key is gone" >&2; exit 1; }
  docker exec "$3-dossier-1" sh -c 'ls /data/backups/dossier-backup-before-import-*.json' >/dev/null || { echo "the backup is gone" >&2; exit 1; }
  ;;
esac
