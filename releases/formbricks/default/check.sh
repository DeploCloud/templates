#!/bin/sh
# The first account with its organization, a survey and an answer to it, through the app's own pages and API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
# A form of a page: the id of what it calls is in one of the page's scripts.
form() {
  for script in $(web "$1" | grep -oE '/_next/static/[^"\\ ]+\.js' | sort -u); do
    action=$(web "${script#/}" | grep -oE "[0-9a-f]{40,42}\"[^()]{0,120}\"$2\"" | head -n 1 | cut -d '"' -f 1)
    [ -z "$action" ] || break
  done
  [ -n "${action:-}" ] || { echo "the page $1 has no $2" >&2; exit 1; }
  answer=$(web "$1" -H "Next-Action: $action" -H "Accept: text/x-component" -H "Content-Type: text/plain;charset=UTF-8" --data "[$3]")
  case $answer in *serverError* | *validationErrors*) echo "$2: $answer" >&2; exit 1 ;; esac
}
login() { web api/auth/sign-in/email -H "Origin: https://app.example.com" -H "Content-Type: application/json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null; }
for _ in $(seq 60); do
  web health >/dev/null 2>&1 && ready=1 && break
  sleep 2
done
[ -n "${ready:-}" ] || { echo "the app does not answer" >&2; exit 1; }
if [ "$1" = seed ]; then
  form setup/signup createUserAction '{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "userLocale": "en-US"}'
  login
  form setup/organization/create createOrganizationAction '{"organizationName": "Kept organization"}'
else
  login || { echo "cannot log in" >&2; exit 1; }
fi
workspace=$(web "" -L | grep -oE 'orkspaceIds?\\*":\[?\\*"[a-z0-9]{20,}' | head -n 1 | grep -oE '[a-z0-9]{20,}$') || true
[ -n "$workspace" ] || { echo "the workspace is gone" >&2; exit 1; }
case $1 in
seed)
  survey=$(web api/v3/surveys -H "Content-Type: application/json" --data "{\"workspaceId\": \"$workspace\", \"name\": \"Kept survey\", \"type\": \"link\", \"status\": \"inProgress\", \"defaultLanguage\": \"en-US\",
    \"blocks\": [{\"id\": \"clbk1234567890123456789012\", \"name\": \"Kept block\", \"elements\": [{\"id\": \"kept\", \"type\": \"openText\", \"headline\": {\"en-US\": \"Kept question\"}, \"required\": true}]}]}" | jq -re .data.id)
  curl -fsS -m 60 "$url/api/v2/client/$workspace/responses" -H "Content-Type: application/json" --data "{\"surveyId\": \"$survey\", \"finished\": true, \"data\": {\"kept\": \"Kept answer\"}}" >/dev/null
  ;;
verify)
  survey=$(web "api/v3/surveys?workspaceId=$workspace" | jq -re '.data[] | select(.name == "Kept survey") | .id') || { echo "the survey is gone" >&2; exit 1; }
  web "api/v3/surveys/$survey" | grep -q "Kept question" || { echo "the survey lost its question" >&2; exit 1; }
  web "api/v3/responses?workspaceId=$workspace&surveyId=$survey" | grep -q "Kept answer" || { echo "the answer is gone" >&2; exit 1; }
  ;;
esac
