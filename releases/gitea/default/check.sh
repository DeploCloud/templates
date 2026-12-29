#!/bin/sh
# The first setup, then a repository with a file and an issue, through the app's own API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "keeper:Kept-by-Deplo-2026" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
case $1 in
seed)
  # The setup page comes with the values of the template: they are sent back as they are.
  page=$(curl -fsS -m 30 "$url/")
  value() { echo "$page" | grep -o "<input[^>]*name=\"$1\"[^>]*>" | sed -n 's/.* value="\([^"]*\)".*/\1/p' | head -n 1; }
  curl -fsS -m 120 -o /dev/null "$url/" \
    -d db_type=sqlite3 --data-urlencode "db_path=$(value db_path)" --data-urlencode "app_name=$(value app_name)" \
    --data-urlencode "app_data_path=$(value app_data_path)" --data-urlencode "run_user=$(value run_user)" \
    --data-urlencode "http_port=$(value http_port)" --data-urlencode "app_url=$(value app_url)" \
    -d admin_name=keeper -d admin_email=keeper@example.com -d admin_passwd=Kept-by-Deplo-2026 -d admin_confirm_passwd=Kept-by-Deplo-2026
  for _ in $(seq 30); do
    api user >/dev/null 2>&1 && break
    sleep 2
  done
  api user/repos --data '{"name": "kept", "auto_init": true}' >/dev/null
  api repos/keeper/kept/contents/kept.txt --data "{\"message\": \"Kept commit\", \"content\": \"$(printf 'Kept file' | base64)\"}" >/dev/null
  api repos/keeper/kept/issues --data '{"title": "Kept issue", "body": "Kept text"}' >/dev/null
  ;;
verify)
  [ "$(api repos/keeper/kept/raw/kept.txt)" = "Kept file" ] || { echo "the repository is gone" >&2; exit 1; }
  api repos/keeper/kept/issues/1 | jq -e '.title == "Kept issue" and .body == "Kept text"' >/dev/null || { echo "the issue is gone" >&2; exit 1; }
  ;;
esac
