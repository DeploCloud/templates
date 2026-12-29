#!/bin/sh
# The first account, a device group and a file on the server. The group's description holds the server's own
# certificate: with another one no installed agent would connect any more.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
app=$3-meshcentral-1
control() {
  docker exec "$app" node /opt/meshcentral/meshcentral/meshctrl.js "$@" --json --url ws://127.0.0.1:4430 --loginuser keeper --loginpass Kept-by-Deplo-2026
}
certificate() { control serverinfo | jq -re .agentCertHash; }
case $1 in
seed)
  web createaccount -o /dev/null -d username=keeper -d email=keeper@example.com -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026
  certificate=$(certificate)
  control adddevicegroup --name "Kept group" --desc "Kept by $certificate" >/dev/null
  printf 'Kept file' | web uploadfile.ashx -o /dev/null -F link=user%2F%2Fkeeper -F "files=@-;filename=kept.txt;type=text/plain"
  ;;
verify)
  web login -o /dev/null -d action=login -d username=keeper -d password=Kept-by-Deplo-2026
  group=$(control listdevicegroups | jq -re '.[] | select(.name == "Kept group") | .desc') || { echo "the device group is gone, or the account" >&2; exit 1; }
  [ "$group" = "Kept by $(certificate)" ] || { echo "the server has another certificate now: $(certificate), not $group" >&2; exit 1; }
  [ "$(web "downloadfile.ashx?link=user%2F%2Fkeeper%2Fkept.txt")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
