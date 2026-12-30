#!/bin/sh
# An agent, a ticket with a reply and a private file, and a stored secret, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" "$url/api/$path" "$@"
}
add() { api "resource/$1" -H "Content-Type: application/json" --data "$2" | jq -re .data.name; }
find() { api "resource/$1" -G --data-urlencode "filters=[[\"$2\",\"=\",\"$3\"]]" --data-urlencode 'fields=["*"]' | jq -ce '.data[0] // empty' | grep .; }
login() { api method/login --data-urlencode "usr=$1" --data-urlencode "pwd=$2" >/dev/null; }
# The first start still makes the site, every other one migrates it.
for _ in $(seq 54); do
  [ "$(docker inspect -f '{{.State.Status}}' "$3-frappe-helpdesk-create-site-1")" = exited ] && api method/ping >/dev/null 2>&1 && break
  sleep 5
done
case $1 in
seed)
  login Administrator "$(docker exec "$3-frappe-helpdesk-create-site-1" printenv ADMIN_PASSWORD 2>/dev/null ||
    docker inspect "$3-frappe-helpdesk-create-site-1" | jq -re '.[0].Config.Env[] | select(startswith("ADMIN_PASSWORD=")) | sub("ADMIN_PASSWORD="; "")')"
  add User '{"email": "keeper@example.com", "first_name": "Keeper", "new_password": "Kept-by-Deplo-2026", "send_welcome_email": 0, "roles": [{"role": "System Manager"}]}' >/dev/null
  add "HD%20Agent" '{"user": "keeper@example.com", "agent_name": "Keeper"}' >/dev/null
  login keeper@example.com Kept-by-Deplo-2026
  ticket=$(add "HD%20Ticket" '{"subject": "Kept ticket", "description": "Kept question", "raised_by": "customer@example.com"}')
  api method/run_doc_method --data-urlencode 'dt=HD Ticket' -d "dn=$ticket" -d method=new_comment --data-urlencode 'args={"content": "Kept comment"}' >/dev/null
  printf 'Kept file' | api method/upload_file -F "file=@-;type=text/plain;filename=kept.txt" -F is_private=1 -F "doctype=HD Ticket" -F "docname=$ticket" >/dev/null
  add "HD%20Article" '{"title": "Kept article", "content": "Kept text"}' >/dev/null
  add "Connected%20App" '{"provider_name": "Kept app", "client_id": "keeper", "client_secret": "kept-secret"}' >/dev/null
  ;;
verify)
  login keeper@example.com Kept-by-Deplo-2026 || { echo "cannot log in" >&2; exit 1; }
  ticket=$(find "HD%20Ticket" subject "Kept ticket" | jq -re '.name') || { echo "the ticket is gone" >&2; exit 1; }
  # The file it was sent is written down as a comment too.
  comments=$(api resource/Comment -G --data-urlencode "filters=[[\"reference_name\",\"=\",\"$ticket\"]]" --data-urlencode 'fields=["*"]')
  echo "$comments" | jq -e 'any(.data[]; .comment_type == "Comment" and (.content | contains("Kept comment")))' >/dev/null || { echo "its comment is gone: $comments" >&2; exit 1; }
  path=$(find File file_name kept.txt | jq -re .file_url) || { echo "the file is not listed" >&2; exit 1; }
  [ "$(curl -fsS -m 30 -b "$jar" "$url$path")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  find "HD%20Article" title "Kept article" | jq -e '.content | contains("Kept text")' >/dev/null || { echo "the article is gone" >&2; exit 1; }
  app=$(find "Connected%20App" provider_name "Kept app" | jq -re .name) || { echo "the connected app is gone" >&2; exit 1; }
  api method/frappe.client.get_password -G --data-urlencode "doctype=Connected App" -d "name=$app" -d fieldname=client_secret | jq -e '.message == "kept-secret"' >/dev/null || { echo "its secret is gone" >&2; exit 1; }
  ;;
esac
