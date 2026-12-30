#!/bin/sh
# An e-mail notifier with the password of its server, a message it sent and a newsletter, through the app's API.
set -eu
url=$2
password=$(docker exec "$3-tautulli-1" printenv ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
signin() {
  token=$(curl -fsS -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url/auth/login" | sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p')
  curl -fsS -H "X-CSRF-Token: $token" -m 60 -b "$jar" -c "$jar" -H "Host: app.example.com" "$url/auth/signin" -d username=admin --data-urlencode "password=$1" -d admin_login=1 -d remember_me=0
}
for _ in $(seq 30); do
  signin "$password" >/dev/null 2>&1 && break
  sleep 2
done
signin "$password" | jq -e '.status == "success"' >/dev/null || { echo "cannot sign in" >&2; exit 1; }
! signin wrong-password >/dev/null 2>&1 || { echo "a wrong password signs in" >&2; exit 1; }
key=$(curl -fsS -m 60 -b "$jar" -H "Host: app.example.com" "$url/settings" | tr '\n' ' ' | sed -n 's/.*id="api_key" value="\([^"]*\)".*/\1/p')
api() {
  cmd=$1
  shift
  answer=$(curl --fail-with-body -sS -m 60 -H "Host: app.example.com" -H "X-Api-Key: $key" "$url/api/v2?cmd=$cmd" "$@") || { echo "$cmd: $answer" >&2; return 1; }
  echo "$answer" | jq .response.data
}
# A mail server that notes how it is signed in to and takes what it gets.
listen() {
  docker exec -d "$3-tautulli-1" timeout 60 python -c '
import socketserver
class Mail(socketserver.StreamRequestHandler):
    def handle(self):
        self.wfile.write(b"220 kept\r\n")
        text = False
        for line in self.rfile:
            word = line[:4].upper()
            if text and line != b".\r\n": continue
            text = word == b"DATA"
            if word == b"AUTH": open("/tmp/kept-mail", "wb").write(line.split()[2])
            self.wfile.write({b"EHLO": b"250-kept\r\n250 AUTH PLAIN\r\n", b"AUTH": b"235 ok\r\n", b"DATA": b"354 go\r\n", b"QUIT": b"221 bye\r\n"}.get(word, b"250 ok\r\n"))
socketserver.ThreadingTCPServer.allow_reuse_address = True
socketserver.ThreadingTCPServer(("127.0.0.1", 2525), Mail).serve_forever()'
  sleep 3
}
case $1 in
seed)
  mail=$(api add_notifier_config -d agent_id=10 | jq -re .notifier_id)
  api set_notifier_config -d "notifier_id=$mail" -d "friendly_name=Kept mail" -d email_smtp_server=127.0.0.1 -d email_smtp_port=2525 -d email_tls=0 -d email_smtp_user=keeper \
    -d email_smtp_password=Kept-by-Deplo-2026 -d email_from=keeper@example.com -d email_to=keeper@example.com -d on_play=1 >/dev/null
  listen "$@"
  api notify -d "notifier_id=$mail" -d "subject=Kept subject" -d "body=Kept notification" >/dev/null
  letter=$(api add_newsletter_config -d agent_id=0 | jq -re .newsletter_id)
  api set_newsletter_config -d "newsletter_id=$letter" -d agent_id=0 -d "friendly_name=Kept newsletter" -d "subject=Kept subject" -d "body=Kept body" --data-urlencode "cron=0 0 * * 0" >/dev/null
  ;;
verify)
  id=$(api get_notifiers | jq -e '.[] | select(.friendly_name == "Kept mail") | .id') || { echo "the notifier is gone" >&2; exit 1; }
  api get_notification_log | jq -e '.data | any(.body_text == "Kept notification" and .success == 1)' >/dev/null || { echo "the notification that was sent is gone" >&2; exit 1; }
  listen "$@"
  api notify -d "notifier_id=$id" -d subject=Kept -d body=Again >/dev/null
  docker exec "$3-tautulli-1" cat /tmp/kept-mail | base64 -d | tr '\0' ' ' | grep -q 'keeper Kept-by-Deplo-2026' || { echo "the notifier lost its password" >&2; exit 1; }
  id=$(api get_newsletters | jq -e '.[] | select(.friendly_name == "Kept newsletter") | .id') || { echo "the newsletter is gone" >&2; exit 1; }
  api "get_newsletter_config&newsletter_id=$id" | jq -e '.subject == "Kept subject"' >/dev/null || { echo "the newsletter lost its text" >&2; exit 1; }
  ;;
esac
