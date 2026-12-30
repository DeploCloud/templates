#!/bin/sh
# It keeps mail in memory only, by design: this proves that it catches one and shows it behind the password.
set -eu
[ "$1" = verify ] || exit 0
url=$2
password=$(docker exec "$3-mailcatcher-auth-1" printenv ADMIN_PASSWORD)
api() { curl -fsS -m 30 -u "admin:$password" "$url/messages$1"; }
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
server=$(docker inspect "$3-mailcatcher-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
curl -fsS -m 30 "smtp://$server:1025" --crlf --mail-from keeper@example.com --mail-rcpt keeper@example.com -T "$mail"
[ "$(curl -s -m 30 -o /dev/null -w '%{http_code}' "$url/messages")" = 401 ] || { echo "the mails are open to anybody" >&2; exit 1; }
id=$(api "" | jq -re '[.[] | select(.subject == "Kept mail")] | last.id') || { echo "the mail did not arrive" >&2; exit 1; }
api "/$id.plain" | grep -q "Kept text" || { echo "the mail lost its text" >&2; exit 1; }
[ "$(api "/$id/parts/kept")" = "Kept file" ] || { echo "the mail lost its attachment" >&2; exit 1; }
