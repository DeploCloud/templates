#!/bin/sh
# A patient with an uploaded document, kept by the admin through the app's own pages.
set -eu
url=$2
password=$(docker exec "$3-openemr-1" printenv OE_PASS)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
web() {
  path=$1
  shift
  curl -fsS -m 90 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@"
}
web "interface/login/login.php?site=default" -o /dev/null
web "interface/main/main_screen.php?auth=login&site=default" -L -o "$work/home" -d new_login_session_management=1 -d languageChoice=1 -d authUser=admin --data-urlencode "clearPass=$password"
csrf=$(web interface/new/new_comprehensive.php | sed -n 's/.*name="csrf_token_form" value="\([^"]*\)".*/\1/p' | head -n 1)
[ -n "$csrf" ] || { echo "cannot log in: $(head -c 2000 "$work/home")" >&2; exit 1; }
patient() { web "interface/patient_file/summary/demographics.php?set_pid=1&csrf_token_form=$csrf"; }
case $1 in
seed)
  web interface/new/new_comprehensive_save.php -o "$work/answer" --data-urlencode "csrf_token_form=$csrf" -d form_fname=Kept -d form_lname=Patient -d form_sex=Female -d form_DOB=1990-01-02 -d form_city=Keptville
  patient | grep -q Keptville || { echo "the patient is not saved: $(head -c 2000 "$work/answer")" >&2; exit 1; }
  printf 'Kept document' >"$work/kept.txt"
  web "library/ajax/upload.php?patient_id=1&parent_id=3&csrf_token_form=$csrf" -o "$work/answer" -F "file=@$work/kept.txt;type=text/plain"
  ;;
verify)
  patient >"$work/patient"
  grep -q Keptville "$work/patient" && grep -q 1990-01-02 "$work/patient" || { echo "the patient is gone" >&2; exit 1; }
  list=$(web "controller.php?document&list&patient_id=1")
  document=$(echo "$list" | grep -o 'doc[a-z_]*id=[0-9]*' | sed 's/.*=//' | head -n 1)
  [ -n "$document" ] || { echo "the document is gone: $list" >&2; exit 1; }
  text=$(web "controller.php?document&retrieve&patient_id=1&document_id=$document&as_file=true")
  [ "$text" = "Kept document" ] || { echo "the document lost its file: $(echo "$text" | head -c 1000)" >&2; exit 1; }
  ;;
esac
