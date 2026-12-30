#!/bin/sh
# A mail with an attachment sent to its mail server, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-maildev-1" printenv MAILDEV_WEB_PASS)
api() { curl -fsS -m 30 -u "admin:$password" "$url/api/$1"; }
kept() { api email | jq -ce '.[] | select(.subject == "Kept mail")'; }
case $1 in
seed)
  mail=$(mktemp)
  trap 'rm -f "$mail"' EXIT
  cat >"$mail" <<'MAIL'
From: Keeper <keeper@example.com>
To: keeper@example.com
Subject: Kept mail
MIME-Version: 1.0
Content-Type: multipart/mixed; boundary=kept

--kept
Content-Type: text/plain

Kept text
--kept
Content-Type: application/octet-stream; name=kept.bin
Content-Disposition: attachment; filename=kept.bin
Content-ID: <kept>
Content-Transfer-Encoding: base64

S2VwdCBmaWxl
--kept--
MAIL
  server=$(docker inspect "$3-maildev-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
  curl -fsS -m 30 "smtp://$server:1025" --crlf --mail-from keeper@example.com --mail-rcpt keeper@example.com -T "$mail"
  for _ in $(seq 15); do
    ! kept >/dev/null || break
    sleep 1
  done
  ;;
verify)
  mail=$(kept) || { echo "the mail is gone" >&2; exit 1; }
  printf '%s' "$mail" | jq -e '.text | contains("Kept text")' >/dev/null || { echo "the mail lost its text" >&2; exit 1; }
  file=$(printf '%s' "$mail" | jq -re '.attachments[0].generatedFileName') || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(api "email/$(printf '%s' "$mail" | jq -r .id)/attachment/$file")" = "Kept file" ] || { echo "the attachment lost its content" >&2; exit 1; }
  ;;
esac
