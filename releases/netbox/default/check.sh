#!/bin/sh
# An API token, a site with a picture and an uploaded script, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
password=$(docker exec "$3-netbox-1" printenv SUPERUSER_PASSWORD)
answer=$(curl -fsS -m 60 -H "Content-Type: application/json" "$url/api/users/tokens/provision/" --data "{\"username\": \"admin\", \"password\": \"$password\"}") || { echo "cannot log in" >&2; exit 1; }
token=$(echo "$answer" | jq -r 'if .version == 1 then .token else "nbt_\(.key).\(.token)" end')
case $1 in
seed)
  # The site's comments hold this token: the scripts people connect go on using theirs.
  site=$(json dcim/sites/ --data "{\"name\": \"Kept site\", \"slug\": \"kept-site\", \"comments\": \"$token\"}" | jq -re .id)
  json ipam/prefixes/ --data "{\"prefix\": \"192.0.2.0/24\", \"description\": \"Kept prefix\", \"scope_type\": \"dcim.site\", \"scope_id\": $site}" >/dev/null
  api extras/image-attachments/ -F object_type=dcim.site -F "object_id=$site" -F "name=Kept picture" -F "image=@$work/kept.png;type=image/png" >/dev/null
  printf 'from extras.scripts import Script\n\n\nclass Kept(Script):\n    class Meta:\n        description = "Kept script"\n\n    def run(self, data, commit):\n        return "Kept output"\n' >"$work/kept.py"
  api extras/scripts/upload/ -F "file=@$work/kept.py" >/dev/null
  ;;
verify)
  site=$(json "dcim/sites/?slug=kept-site" | jq -ce .results[0]) || { echo "the site is gone" >&2; exit 1; }
  token=$(echo "$site" | jq -r .comments)
  json ipam/prefixes/ | jq -e 'any(.results[]; .prefix == "192.0.2.0/24" and .description == "Kept prefix" and .scope.name == "Kept site")' >/dev/null || { echo "the earlier token or the prefix is gone" >&2; exit 1; }
  image=$(json extras/image-attachments/ | jq -re '.results[] | select(.name == "Kept picture") | .image') || { echo "the picture is gone" >&2; exit 1; }
  curl -fsS -m 30 -H "Authorization: Bearer $token" "$url/${image#*://*/}" | cmp -s - "$work/kept.png" || { echo "its file is gone" >&2; exit 1; }
  # The description comes from the script's own file.
  script=$(json extras/scripts/ | jq -re '.results[] | select(.name == "Kept" and .description == "Kept script") | .id') || { echo "the script is gone" >&2; exit 1; }
  json "extras/scripts/$script/" --data '{"data": {}, "commit": false}' >/dev/null
  for _ in $(seq 30); do
    result=$(json "extras/scripts/$script/" | jq -c .result)
    ! echo "$result" | jq -e '.status.value == "completed" and .data.output == "Kept output"' >/dev/null || exit 0
    sleep 2
  done
  echo "the script does not run: $result" >&2
  exit 1
  ;;
esac
