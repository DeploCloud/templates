#!/bin/sh
# A contact with a picture and a sender identity, through the app's own pages. The app signs in with a mail account and has
# none of its own, so a small stand-in for the mail server answers inside its container.
set -eu
if [ "$1" = inputs ]; then
  printf 'MAIL_IMAP_SERVER=localhost\nMAIL_SMTP_SERVER=localhost\n'
  exit
fi
url=$2
box=$3-roundcube-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
png=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
if ! docker exec "$box" test -e /tmp/kept.php; then
  docker exec "$box" sh -c 'openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=localhost -addext subjectAltName=DNS:localhost \
    -keyout /tmp/kept.key -out /usr/local/share/ca-certificates/kept.crt && update-ca-certificates' >/dev/null 2>&1
  docker exec -i "$box" sh -c 'cat >/tmp/kept.php' <<'P'
<?php
$tls = ['local_cert' => '/usr/local/share/ca-certificates/kept.crt', 'local_pk' => '/tmp/kept.key'];
$server = stream_socket_server('ssl://127.0.0.1:993', $code, $error, STREAM_SERVER_BIND | STREAM_SERVER_LISTEN, stream_context_create(['ssl' => $tls]));
while (true) {
    if (!$client = @stream_socket_accept($server, 3600)) continue;
    fwrite($client, "* OK ready\r\n");
    while ($line = fgets($client)) {
        [$tag, $command, $rest] = explode(' ', trim($line), 3) + ['', '', ''];
        $result = 'OK done';
        switch (strtoupper($command)) {
            case 'CAPABILITY': fwrite($client, "* CAPABILITY IMAP4rev1\r\n"); break;
            case 'LOGIN': if (!str_contains($rest, 'keeper@example.com') || !str_contains($rest, 'Kept-by-Deplo-2026')) $result = 'NO refused'; break;
            case 'LIST': case 'LSUB': fwrite($client, "* $command () \"/\" " . (str_ends_with($rest, '""') ? '""' : 'INBOX') . "\r\n"); break;
            case 'SELECT': fwrite($client, "* 0 EXISTS\r\n* OK [UIDVALIDITY 1] kept\r\n"); break;
            case 'LOGOUT': fwrite($client, "* BYE\r\n");
        }
        fwrite($client, "$tag $result\r\n");
    }
    fclose($client);
}
P
  docker exec -d "$box" php /tmp/kept.php
  sleep 2
fi
page() {
  path=$1
  shift
  curl -fsS -m 30 -b "$work/jar" -c "$work/jar" "$url/?$path" "$@"
}
token() { sed -n 's/.*"request_token":"\([^"]*\)".*/\1/p' | head -n 1; }
form=$(page _task=login | token)
login() { page _task=login --data-urlencode "_token=$form" --data "_task=login&_action=login&_user=keeper@example.com&_pass=$1" -o /dev/null -w '%{redirect_url}'; }
case $(login Kept-by-Deplo-2026) in *_task=mail*) ;; *) echo "cannot log in" >&2; exit 1 ;; esac
key=$(page _task=addressbook | token)
case $1 in
seed)
  printf 'BEGIN:VCARD\r\nVERSION:3.0\r\nN:Contact;Kept;;;\r\nFN:Kept Contact\r\nEMAIL:contact@example.com\r\nNOTE:Kept text\r\nPHOTO;ENCODING=b;TYPE=PNG:%s\r\nEND:VCARD\r\n' "$png" >"$work/kept.vcf"
  page "_task=addressbook&_action=import" -F "_token=$key" -F _target=0 -F _framed=1 -F "_file[]=@$work/kept.vcf;type=text/vcard" >/dev/null
  page "_task=settings&_action=save-identity" --data-urlencode "_token=$key" --data "_framed=1&_iid=&_name=Kept+name&_email=kept-name@example.com&_signature=Kept+text" >/dev/null
  ;;
verify)
  card=$(page "_task=addressbook&_action=export&_source=0&_token=$key" | tr -d '\r\n ')
  case $card in *KeptContact*contact@example.com*) ;; *) echo "the contact is gone" >&2; exit 1 ;; esac
  case $card in *"$png"*) ;; *) echo "the contact's picture is gone: $card" >&2; exit 1 ;; esac
  page "_task=settings&_action=identities" | grep -q "kept-name@example.com" || { echo "the identity is gone" >&2; exit 1; }
  ;;
esac
