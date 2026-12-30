#!/bin/sh
# The first account, an app with its icon, and a visit with an event, sent the way a site does.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/icon.png"
login() {
  key=$(curl -fsS -m 30 -u keeper:Kept-by-Deplo-2026 "$url/api-key") || { echo "cannot log in" >&2; exit 1; }
}
read_api() {
  path=$1
  shift
  curl -fsS -m 30 -G "$url/o$path" --data-urlencode "api_key=$key" "$@"
}
events() {
  read_api "" -d "app_id=$app" -d method=events --data-urlencode "event=Kept event" -d period=30days | jq -e '[.. | objects | .c? | numbers] | max == 3' >/dev/null
}
case $1 in
seed)
  # The pages answer before the database is ready.
  for _ in $(seq 60); do
    csrf=$(curl -fsS -m 30 -b "$work/jar" -c "$work/jar" "$url/setup" 2>/dev/null | grep -o '<input[^>]*name="_csrf"[^>]*>' | sed -n '1s/.*value="\([^"]*\)".*/\1/p')
    [ -z "$csrf" ] || break
    sleep 2
  done
  for _ in $(seq 15); do
    code=$(curl -sS -m 60 -o "$work/answer" -w '%{http_code} %{redirect_url}' -b "$work/jar" -c "$work/jar" "$url/setup" --data-urlencode "_csrf=$csrf" \
      -d full_name=Keeper -d username=keeper -d email=keeper@example.com -d password=Kept-by-Deplo-2026)
    case $code in *dashboard*) break ;; 503*) sleep 2 ;; *) echo "cannot set up: $code $(head -c 600 "$work/answer")" >&2; exit 1 ;; esac
  done
  login
  app=$(curl -fsS -m 60 "$url/i/apps/create" -F "api_key=$key" -F "app_image=@$work/icon.png;type=image/png" \
    -F 'args={"name": "Kept app", "type": "web", "country": "IT", "timezone": "Etc/UTC", "category": "1"}')
  key_app=$(echo "$app" | jq -re .key) || { echo "cannot create the app: $app" >&2; exit 1; }
  app=$(echo "$app" | jq -re ._id)
  curl -fsS -m 30 "$url/i" --data-urlencode "app_key=$key_app" -d device_id=kept-device -d begin_session=1 --data-urlencode 'metrics={"_os": "Linux", "_browser": "Firefox"}' \
    --data-urlencode 'events=[{"key": "Kept event", "count": 3}]' >/dev/null
  for _ in $(seq 60); do
    events 2>/dev/null && exit
    sleep 2
  done
  echo "the event was not counted: $(read_api "" -d "app_id=$app" -d method=events --data-urlencode "event=Kept event" -d period=30days)" >&2
  exit 1
  ;;
verify)
  login
  app=$(read_api /apps/all | jq -re '.admin_of[] | select(.name == "Kept app") | ._id') || { echo "the app is gone" >&2; exit 1; }
  events || { echo "its event is gone" >&2; exit 1; }
  curl -fsS -m 30 -o "$work/default" "$url/appimages/none.png"
  curl -fsS -m 30 -o "$work/kept" "$url/appimages/$app.png"
  [ "$(head -c 4 "$work/kept" | tail -c 3)" = PNG ] && ! cmp -s "$work/default" "$work/kept" || { echo "its icon is gone" >&2; exit 1; }
  ;;
esac
