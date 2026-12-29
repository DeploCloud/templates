#!/bin/sh
# The first setup, then a task with an attached file, through the pages and the API the site uses.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 120 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
rpc() { web api/jsonrpc -H "X-Requested-With: XMLHttpRequest" -H "Content-Type: application/json" --data "{\"jsonrpc\": \"2.0\", \"id\": 1, \"method\": \"leantime.rpc.$1\", \"params\": $2}"; }
touch "$work/jar"
case $1 in
seed)
  web install -o /dev/null
  next=$(web install -o /dev/null -w '%{redirect_url}' -d email=keeper@example.com -d firstname=Kept -d lastname=Keeper -d company=Kept -d install=Install)
  invite=${next#*://*/}
  case $invite in auth/userInvite/*) ;; *) echo "no setup: $next" >&2; exit 1 ;; esac
  web "$invite" -o /dev/null -d saveAccount=1 -d step=1 -d "name=Kept Keeper" -d jobTitle=Keeper -d password=Kept-by-Deplo-2026
  web "$invite" -o /dev/null -d step=2 -d theme=default -d themeFont=roboto
  web "$invite" -o /dev/null -d step=3 -d colormode=light -d colorscheme=themeDefault
  web "$invite" -o /dev/null -d step=4 -d daySchedule-workStart=09:00 -d daySchedule-lunch=12:00 -d daySchedule-workEnd=17:00
  web "$invite" -o /dev/null -d step=5
  project=$(rpc Projects.Projects.getAll '{}' | jq -re '[.. | objects | select(has("id") and has("name")) | .id] | first')
  answer=$(rpc Tickets.Tickets.addTicket "{\"values\": {\"headline\": \"Kept task\", \"description\": \"Kept text\", \"projectId\": $project}}")
  id=$(echo "$answer" | jq -re '.result | numbers // .[0]') || { echo "no task: $answer" >&2; exit 1; }
  printf 'Kept file' >"$work/kept.txt"
  web "api/files?module=ticket&moduleId=$id" -o /dev/null -F "file=@$work/kept.txt;type=text/plain"
  ;;
verify)
  web auth/login -o /dev/null
  web auth/login -o /dev/null -d username=keeper@example.com -d password=Kept-by-Deplo-2026
  id=$(rpc Tickets.Tickets.getAll '{}' | jq -re '.result[]? | select(.headline == "Kept task") | .id' 2>/dev/null) || { echo "the task is gone, or nobody can log in" >&2; exit 1; }
  rpc Tickets.Tickets.getTicket "{\"id\": $id}" | jq -e '.result.description | contains("Kept text")' >/dev/null || { echo "the task lost its text" >&2; exit 1; }
  file=$(rpc Files.Files.getFilesByModule "{\"module\": \"ticket\", \"entityId\": $id}" | jq -re '.result[] | select(.realName | startswith("kept")) | .encName') || { echo "its file is gone" >&2; exit 1; }
  [ "$(web "files/get?encName=$file")" = "Kept file" ] || { echo "the file lost its content" >&2; exit 1; }
  ;;
esac
