#!/bin/sh
# A project with a check, what a job sent to it, and an alert with its secret. The project's name holds its API key:
# the app only knows the key's hash, made with the app's own secret.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url/$path" "$@"
}
post() {
  path=$1
  shift
  web "$path" --data-urlencode "csrfmiddlewaretoken=$(awk '$6 == "csrftoken" {print $7}' "$jar")" "$@"
}
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Host: app.example.com" -H "X-Api-Key: $key" "$url/api/v3/$path" "$@"
}
email=$(docker exec "$3-healthchecks-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-healthchecks-1" printenv ADMIN_PASSWORD)
web accounts/login/ -o /dev/null
post accounts/login/ -o /dev/null -d action=login --data-urlencode "email=$email" --data-urlencode "password=$password"
[ "$(web accounts/profile/ -o /dev/null -w '%{http_code}')" = 200 ] || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  project=$(post projects/add/ -o /dev/null -w '%{redirect_url}' -d name=Kept | sed -n 's|.*/projects/\([^/]*\)/.*|\1|p')
  key=$(post "projects/$project/settings/" -d create_key=api_key | sed -n 's/.*value="\(hcw_[^"]*\)".*/\1/p')
  post "projects/$project/settings/" -o /dev/null -d set_project_name=1 -d "name=Kept $key"
  check=$(api checks/ --data '{"name": "Kept job", "tags": "kept", "timeout": 86400, "grace": 3600}' | jq -re .uuid)
  curl -fsS -m 30 -o /dev/null -H "Host: app.example.com" "$url/ping/$check" --data-binary "Kept output"
  post "projects/$project/add_webhook/" -o /dev/null -d "name=Kept alert" -d method_down=POST -d url_down=https://kept.example.com/down \
    --data-urlencode "headers_down=Authorization: Kept-by-Deplo-2026" -d method_up=GET
  ;;
verify)
  key=$(web "" | grep -o 'Kept hcw_[A-Za-z0-9_-]*' | head -n 1 | cut -d ' ' -f 2) && [ -n "$key" ] || { echo "the project is gone" >&2; exit 1; }
  check=$(api checks/ | jq -re '.checks[] | select(.name == "Kept job" and .status == "up") | .uuid') || { echo "the check is gone, or its API key is refused" >&2; exit 1; }
  [ "$(api "checks/$check/pings/1/body")" = "Kept output" ] || { echo "the job's output is gone" >&2; exit 1; }
  alert=$(api channels/ | jq -re '.channels[] | select(.name == "Kept alert") | .id') || { echo "the alert is gone" >&2; exit 1; }
  web "integrations/$alert/edit/" | grep -q "Authorization: Kept-by-Deplo-2026" || { echo "the alert lost its secret" >&2; exit 1; }
  ;;
esac
