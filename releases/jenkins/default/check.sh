#!/bin/sh
# An account and its job with a finished build and the file it made, through the app's own API.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -u "$user" -H "Jenkins-Crumb: ${crumb:-}" "$url/$path" "$@"
}
login() {
  user=$1
  : >"$jar"
  # The admin's password is set a moment after the app answers.
  for _ in $(seq 60); do
    crumb=$(api crumbIssuer/api/json 2>/dev/null | jq -re .crumb) && return
    sleep 2
  done
  echo "cannot log in" >&2
  exit 1
}
keeper=keeper:Kept-by-Deplo-2026
case $1 in
seed)
  login "admin:$(docker exec "$3-jenkins-1" printenv JENKINS_ADMIN_PASSWORD)"
  api securityRealm/createAccountByAdmin -o /dev/null -d username=keeper -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026 -d fullname=Keeper -d email=keeper@example.com
  login "$keeper"
  api "createItem?name=kept" -H "Content-Type: application/xml" --data-binary '<project><description>Kept job</description><builders>
    <hudson.tasks.Shell><command>echo "Kept output"; printf "Kept file" >kept.txt</command></hudson.tasks.Shell></builders><publishers>
    <hudson.tasks.ArtifactArchiver><artifacts>kept.txt</artifacts></hudson.tasks.ArtifactArchiver></publishers></project>'
  api job/kept/build -X POST
  for _ in $(seq 60); do
    api job/kept/1/api/json 2>/dev/null | jq -e '.result == "SUCCESS"' >/dev/null && exit
    sleep 2
  done
  echo "the build did not finish: $(api job/kept/api/json)" >&2
  exit 1
  ;;
verify)
  curl -fsS -m 30 -u "$keeper" "$url/whoAmI/api/json" | jq -e '.name == "keeper"' >/dev/null || { echo "the account is gone" >&2; exit 1; }
  login "$keeper"
  api job/kept/api/json | jq -e '.description == "Kept job"' >/dev/null || { echo "the job is gone" >&2; exit 1; }
  api job/kept/1/consoleText | grep -qx "Kept output" || { echo "the build's log is gone" >&2; exit 1; }
  [ "$(api job/kept/1/artifact/kept.txt)" = "Kept file" ] || { echo "the build's file is gone" >&2; exit 1; }
  ;;
esac
