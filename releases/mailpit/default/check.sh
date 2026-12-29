#!/bin/sh
# A mail with an attachment sent to its mail server, and the tag it gets, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-mailpit-1" printenv MP_UI_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" "$url/api/v1/$path" "$@"
}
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
Content-Transfer-Encoding: base64

S2VwdCBmaWxl
--kept--
MAIL
  server=$(docker inspect "$3-mailpit-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
  curl -fsS -m 30 "smtp://$server:1025" --crlf --mail-from keeper@example.com --mail-rcpt keeper@example.com -T "$mail"
  id=$(api messages | jq -re '.messages[0].ID')
  api tags -X PUT --data "{\"IDs\": [\"$id\"], \"Tags\": [\"Kept\"]}" >/dev/null
  ;;
verify)
  id=$(api "search?query=tag:Kept" | jq -re '.messages[] | select(.Subject == "Kept mail") | .ID') || { echo "the mail is gone" >&2; exit 1; }
  mail=$(api "message/$id")
  echo "$mail" | jq -e '.Text | contains("Kept text")' >/dev/null || { echo "the mail lost its text" >&2; exit 1; }
  part=$(echo "$mail" | jq -re '.Attachments[] | select(.FileName == "kept.bin") | .PartID') || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(api "message/$id/part/$part")" = "Kept file" ] || { echo "the attachment lost its content" >&2; exit 1; }
  ;;
esac
