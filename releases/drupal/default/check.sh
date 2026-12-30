#!/bin/sh
# The first setup, a block of text and the account's picture, through the app's own pages.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
web() {
  path=$1
  shift
  curl -sS -L -m 200 -b "$work/jar" -c "$work/jar" -o "$work/page" -w '%{http_code}' "$url/${path#/}" "$@"
}
hidden() { grep -o "<input[^>]*name=\"$1\"[^>]*>" "$work/page" | tail -n 1 | sed -n 's/.* value="\([^"]*\)".*/\1/p'; }
# send <path> <form's name in the code> <fields>: sends the form of the page read last.
send() {
  path=$1
  form=$2
  shift 2
  code=$(web "$path" -F "form_id=$form" -F "form_build_id=$(hidden form_build_id)" -F "form_token=$(hidden form_token)" "$@")
  [ "$code" = 200 ] || { echo "$form answers $code: $(sed 's/<[^>]*>//g' "$work/page" | grep -v '^ *$' | head -n 40)" >&2; exit 1; }
}
login() {
  web user/login >/dev/null
  send user/login user_login_form -F name=keeper -F pass=Kept-by-Deplo-2026 -F "op=Log in"
  grep -q "user/logout" "$work/page" || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  # Without scripts the installer goes on by itself, one page after the other.
  next="core/install.php?langcode=en&profile=standard"
  for _ in $(seq 200); do
    web "$next" >/dev/null
    next=$(sed -n 's/.*http-equiv="Refresh" content="0; URL=\([^"]*\)".*/\1/Ip' "$work/page" | head -n 1 | sed 's/&amp;/\&/g; s|^https*://[^/]*||')
    [ -n "$next" ] || break
  done
  grep -q install_configure_form "$work/page" || { echo "the installer stops: $(sed 's/<[^>]*>//g' "$work/page" | grep -v '^ *$' | head -n 40)" >&2; exit 1; }
  send "core/install.php?langcode=en&profile=standard" install_configure_form -F "site_name=Kept site" -F site_mail=keeper@example.com -F "account[name]=keeper" \
    -F "account[pass][pass1]=Kept-by-Deplo-2026" -F "account[pass][pass2]=Kept-by-Deplo-2026" -F "account[mail]=keeper@example.com" -F date_default_timezone=UTC -F "op=Save and continue"
  : >"$work/jar"
  login
  web block/add/basic >/dev/null
  send block/add/basic block_content_basic_form -F "info[0][value]=Kept block" -F "body[0][value]=Kept text" -F "body[0][format]=basic_html" -F "op=Save"
  web user/1/edit >/dev/null
  account="-F mail=keeper@example.com -F name=keeper -F status=1 -F roles[administrator]=administrator -F timezone=UTC"
  send user/1/edit user_form $account -F "files[user_picture_0]=@$work/kept.png;type=image/png" -F "user_picture_0_upload_button=Upload"
  send user/1/edit user_form $account -F "user_picture[0][fids]=$(hidden 'user_picture\[0\]\[fids\]')" -F "user_picture[0][display]=1" -F "op=Save"
  grep -q "changes have been saved" "$work/page" || { echo "the picture is not saved: $(sed 's/<[^>]*>//g' "$work/page" | grep -v '^ *$' | grep -iE -A3 'error|required|not ' | head -n 20)" >&2; exit 1; }
  ;;
verify)
  login
  web admin/content/block/1 >/dev/null
  grep -q "Kept site" "$work/page" || { echo "the site lost its name" >&2; exit 1; }
  grep -q "Kept block" "$work/page" && grep -q "Kept text" "$work/page" || { echo "the block is gone" >&2; exit 1; }
  web user/1/edit >/dev/null
  file=$(grep -o '/sites/default/files/pictures/[^"? ]*kept[^"? ]*' "$work/page" | head -n 1)
  [ -n "$file" ] && [ "$(web "$file")" = 200 ] && cmp -s "$work/page" "$work/kept.png" || { echo "the picture is gone: $file" >&2; exit 1; }
  ;;
esac
