#!/bin/sh
# A ticket with a file attached, the way the app's own pages send them.
set -eu
url=$2
password=$(docker exec "$3-glpi-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/$path" "$@"
}
web "" -o /dev/null
web front/login.php -o /dev/null -d login_name=glpi --data-urlencode "login_password=$password"
web front/central.php | grep -q "logout" || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  # The page puts 23 characters before the name, the server takes them off.
  file=$(printf 'Kept file' | web ajax/fileupload.php -F name=_uploader_filename -F "_uploader_filename[]=@-;filename=6593a1b2c3d4e5.12345678kept.txt;type=text/plain" | jq -ce '._uploader_filename[0]')
  web front/ticket.form.php -o /dev/null -d add=1 -d entities_id=0 -d type=1 -d urgency=3 -d impact=3 -d priority=3 --data-urlencode "name=Kept ticket" --data-urlencode "content=<p>Kept text</p>" \
    --data-urlencode "_filename[0]=$(echo "$file" | jq -r .name)" --data-urlencode "_prefix_filename[0]=$(echo "$file" | jq -r .prefix)" -d "_tag_filename[0]=2f3c6c1e-7f0b4f0e-9f576f1f5a4f0a.01000000"
  ;;
verify)
  ticket=$(web 'ajax/common.tabs.php?_target=/front/ticket.form.php&_itemtype=Ticket&_glpi_tab=Ticket$main&id=1') || { echo "the ticket is gone" >&2; exit 1; }
  echo "$ticket" | grep -q "Kept ticket" && echo "$ticket" | grep -q "Kept text" || { echo "the ticket is gone" >&2; exit 1; }
  file=$(echo "$ticket" | grep -o 'document.send.php?docid=[0-9]*' | head -n 1) || { echo "the ticket lost its file" >&2; exit 1; }
  [ "$(web "front/$file")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  ;;
esac
