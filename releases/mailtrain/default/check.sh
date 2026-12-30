#!/bin/sh
# A list with a subscriber, a template with a file and a mail server with its password, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-mailtrain-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar" "$jar.txt"' EXIT
web() { curl -fsS -m 60 -b "$jar" -c "$jar" "$@"; }
token=$(web "$url/login" | sed -n "s/.*window\.csrfToken = '\([^']*\)'.*/\1/p")
api() {
  path=$1
  shift
  web -H "X-CSRF-TOKEN: $token" "$url/rest/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
find_id() { json "$1" --data "{\"operation\": \"getBy\", \"column\": $2, \"values\": [\"$3\"]}" | jq -re '.[0][0]'; }
jq -n --arg password "$password" '{username: "admin", $password}' | json login --data @- >/dev/null && json lists-table --data '{"operation": "getBy", "column": 1, "values": []}' >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  list=$(json lists --data '{"name": "Kept list", "description": "", "default_form": null, "public_subscribe": true, "unsubscription_mode": 0, "contact_email": "keeper@example.com", "homepage": "",
    "namespace": 1, "to_name": "", "listunsubscribe_disabled": false, "send_configuration": 1, "fieldWizard": "none"}')
  json "subscriptions/$list" --data '{"email": "reader@example.com", "status": 1, "is_test": false, "tz": null}' >/dev/null
  json send-configurations --data '{"name": "Kept server", "description": "", "from_email": "keeper@example.com", "from_email_overridable": false, "from_name": "Keeper", "from_name_overridable": false, "reply_to": "",
    "reply_to_overridable": false, "x_mailer": "", "verp_hostname": null, "verp_disable_sender_header": false, "namespace": 1, "mailer_type": "generic_smtp",
    "mailer_settings": {"hostname": "mail.example.com", "port": 587, "encryption": "STARTTLS", "useAuth": true, "user": "keeper", "password": "Kept-by-Deplo-2026", "allowSelfSigned": false, "maxConnections": 5, "throttling": 0, "maxMessages": 100, "logTransactions": false}}' >/dev/null
  template=$(json templates --data '{"name": "Kept template", "description": "", "type": "codeeditor", "tag_language": "simple", "data": {}, "html": "<p>Kept words</p>", "text": "Kept words", "namespace": 1}')
  echo "Kept file" >"$jar.txt"
  api "files/template/file/$template" -F "files[]=@$jar.txt;filename=kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  list=$(find_id lists-table 1 "Kept list") || { echo "the list is gone" >&2; exit 1; }
  find_id "subscriptions-table/$list" 2 reader@example.com >/dev/null || { echo "its subscriber is gone" >&2; exit 1; }
  server=$(find_id send-configurations-table 1 "Kept server") || { echo "the mail server is gone" >&2; exit 1; }
  api "send-configurations-private/$server" | jq -e '.mailer_settings.password == "Kept-by-Deplo-2026"' >/dev/null || { echo "its password is gone" >&2; exit 1; }
  template=$(find_id templates-table 1 "Kept template") || { echo "the template is gone" >&2; exit 1; }
  file=$(api "files-list/template/file/$template" | jq -re '.[] | select(.originalname == "kept.txt") | .id') || { echo "its file is gone" >&2; exit 1; }
  [ "$(api "files/template/file/$file")" = "Kept file" ] || { echo "its file is empty" >&2; exit 1; }
  ;;
esac
