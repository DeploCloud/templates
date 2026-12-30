#!/bin/sh
# A member with an uploaded file and a public link to it, through the API of the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-kodbox-1" printenv KODBOX_ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
{ echo "Kept file"; seq 20000; } >"$work/kept.txt"
api() {
  path=$1
  shift
  # A name like the one of its own apps: a browser's needs a token in every request.
  answer=$(curl -fsS -m 60 -A kodbox -b "$work/jar" -c "$work/jar" "$url/?$path" "$@") || { echo "$path does not answer" >&2; exit 1; }
  printf %s "$answer" | jq -e '.code == true' >/dev/null || { echo "$path: $(printf %s "$answer" | cut -c1-500)" >&2; exit 1; }
  printf %s "$answer"
}
login() {
  rm -f "$work/jar"
  api user/index/loginSubmit --data-urlencode "name=$1" --data-urlencode "password=$2" >/dev/null
  home=$(api user/view/options | jq -re .data.user.myhome)
}
case $1 in
seed)
  login admin "$password"
  api admin/member/add -d name=keeper -d nickName=Keeper -d password=Kept-by-Deplo-2026 -d email=keeper@example.com -d roleID=2 \
    --data-urlencode 'groupInfo={"1":"1"}' >/dev/null
  login keeper Kept-by-Deplo-2026
  file=$(api explorer/upload/fileUpload -F "path=$home" -F name=kept.txt -F "file=@$work/kept.txt;type=text/plain" | jq -re .info)
  share=$(api explorer/userShare/add --data-urlencode "path=$file" -d isLink=1 --data-urlencode "title=Kept link" | jq -re .data.shareID)
  # A new link always gets a random address.
  api explorer/userShare/edit -d "shareID=$share" -d isLink=1 -d hash=kept-link >/dev/null
  ;;
verify)
  # The program lives in the volume: a newer image has to bring its own there.
  docker exec "$3-kodbox-1" cmp /usr/src/kodbox/config/version.php /var/www/html/config/version.php || { echo "the app still runs its old version" >&2; exit 1; }
  # Whoever reaches an open setup names the administrator.
  curl -fsS -m 60 -A kodbox "$url/?install/index/env" | jq -e '.code == false' >/dev/null || { echo "the setup is open to visitors" >&2; exit 1; }
  ! curl -fsS -m 60 -A kodbox "$url/" | grep -q controller/install || { echo "the page is the setup's" >&2; exit 1; }
  login admin "$password"
  login keeper Kept-by-Deplo-2026
  file=$(api explorer/list/path --data-urlencode "path=$home" | jq -re '.data.fileList[] | select(.name == "kept.txt") | .path') || { echo "the file is gone" >&2; exit 1; }
  curl -fsS -m 60 -A kodbox -b "$work/jar" -G "$url/?explorer/index/fileOut" --data-urlencode "path=$file" | cmp -s - "$work/kept.txt" || { echo "the file lost its content" >&2; exit 1; }
  curl -fsSg -m 60 -A kodbox "$url/?explorer/share/fileOut&path=%7BshareItemLink:kept-link%7D/" >"$work/shared" || true
  cmp -s "$work/shared" "$work/kept.txt" || { echo "the public link is gone: $(sed '1,/<body/d' "$work/shared" | head -c 500)" >&2; exit 1; }
  ;;
esac
