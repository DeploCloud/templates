#!/bin/sh
# A published bot, an answer given to it and a stored password, by a user who signs in with the code sent by mail, through the app's own API.
# The mail server is this script, in the builder's container.
set -eu
[ "$1" != inputs ] || { printf 'SMTP_HOST=localhost\nSMTP_USERNAME=keeper@example.com\nSMTP_PASSWORD=Kept-by-Deplo-2026\n'; exit; }
url=$2
jar=$(mktemp)
code=$(mktemp)
trap 'rm -f "$jar" "$code"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "X-Forwarded-Host: app.example.com" -H "Origin: https://app.example.com" "$url/api/$path" "$@"
}
json() {
  path=$1
  body=$2
  api "$path" -H "Content-Type: application/json" --data "$body"
}
for _ in $(seq 60); do
  api auth/csrf >/dev/null 2>&1 && ready=1 && break
  sleep 2
done
[ -n "${ready:-}" ] || { echo "the app does not answer" >&2; exit 1; }
docker exec -i "$3-typebot-builder-1" node - >"$code" 2>&1 <<'JS' &
setTimeout(() => process.exit(1), 150000)
require("net").createServer((socket) => {
  let mail = "", data = false
  socket.write("220 kept\r\n")
  socket.on("data", (chunk) => {
    mail += chunk
    if (data) {
      if (!mail.endsWith("\r\n.\r\n")) return
      console.log(mail.replace(/=\r\n/g, "").match(/<code[^>]*>(\d{6})/)?.[1] ?? mail)
      socket.end("250 ok\r\n", () => process.exit())
    } else if (mail.startsWith("EHLO")) socket.write("250-kept\r\n250 AUTH PLAIN\r\n")
    else if (mail.startsWith("AUTH")) socket.write("235 ok\r\n")
    else if (mail.startsWith("DATA")) { data = true; socket.write("354 go\r\n") }
    else socket.write("250 ok\r\n")
    if (!data || mail.startsWith("DATA")) mail = ""
  })
}).listen(587)
JS
listener=$!
sleep 3
# It sends one code a minute.
for _ in $(seq 8); do
  answer=$(api auth/signin/nodemailer -H "X-Auth-Return-Redirect: 1" --data-urlencode "csrfToken=$(api auth/csrf | jq -r .csrfToken)" --data-urlencode "email=keeper@example.com")
  case $answer in *error=*) sleep 13 ;; *) break ;; esac
done
wait "$listener" || true
api "auth/callback/nodemailer?token=$(cat "$code")&email=keeper%40example.com" >/dev/null
api auth/session | jq -e '.user.email == "keeper@example.com"' >/dev/null || { echo "cannot sign in: $answer $(cat "$code")" >&2; exit 1; }
space=$(api v1/workspaces | jq -re '.workspaces[0].id')
case $1 in
seed)
  bot=$(json v1/typebots "{\"workspaceId\": \"$space\", \"typebot\": {\"name\": \"Kept bot\", \"publicId\": \"kept-bot\",
    \"events\": [{\"id\": \"start\", \"type\": \"start\", \"outgoingEdgeId\": \"edge\", \"graphCoordinates\": {\"x\": 0, \"y\": 0}}],
    \"edges\": [{\"id\": \"edge\", \"from\": {\"eventId\": \"start\"}, \"to\": {\"groupId\": \"group\"}}],
    \"groups\": [{\"id\": \"group\", \"title\": \"Kept group\", \"graphCoordinates\": {\"x\": 200, \"y\": 0}, \"blocks\": [
      {\"id\": \"question\", \"type\": \"text\", \"content\": {\"richText\": [{\"type\": \"p\", \"children\": [{\"text\": \"Kept question\"}]}]}}, {\"id\": \"answer\", \"type\": \"text input\"}]}]}}" | jq -re .typebot.id)
  json "v1/typebots/$bot/publish" '{}' >/dev/null
  viewer=http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$3-typebot-viewer-1"):3000
  session=$(curl -fsS -m 60 "$viewer/api/v1/typebots/kept-bot/startChat" -H "Content-Type: application/json" --data '{}' | jq -re .sessionId)
  curl -fsS -m 60 "$viewer/api/v1/sessions/$session/continueChat" -H "Content-Type: application/json" --data '{"message": {"type": "text", "text": "Kept answer"}}' >/dev/null
  json orpc/credentials/createCredentials "{\"json\": {\"scope\": \"workspace\", \"workspaceId\": \"$space\", \"credentials\": {\"type\": \"smtp\", \"name\": \"Kept mail\",
    \"data\": {\"host\": \"mail.example.com\", \"port\": 587, \"username\": \"keeper\", \"password\": \"kept-secret\", \"from\": {\"email\": \"keeper@example.com\", \"name\": \"Keeper\"}}}}}" >/dev/null
  ;;
verify)
  bot=$(api "v1/typebots?workspaceId=$space" | jq -re '.typebots[] | select(.name == "Kept bot") | .id') || { echo "the bot is gone" >&2; exit 1; }
  api "v1/typebots/$bot/publishedTypebot" | grep -q "Kept question" || { echo "the published bot lost its question" >&2; exit 1; }
  api "v1/typebots/$bot/results?timeFilter=allTime" | grep -q "Kept answer" || { echo "the answer is gone" >&2; exit 1; }
  secret=$(json orpc/credentials/listCredentials "{\"json\": {\"scope\": \"workspace\", \"workspaceId\": \"$space\"}}" | jq -re '.json.credentials[] | select(.name == "Kept mail") | .id') ||
    { echo "the stored password is gone" >&2; exit 1; }
  json orpc/credentials/getCredentials "{\"json\": {\"scope\": \"workspace\", \"workspaceId\": \"$space\", \"credentialsId\": \"$secret\"}}" | grep -q kept-secret ||
    { echo "the stored password cannot be read" >&2; exit 1; }
  ;;
esac
