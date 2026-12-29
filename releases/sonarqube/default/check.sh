#!/bin/sh
# An account and a scanned project with an issue someone commented, through the app's own API and the scanner it ships.
set -eu
url=$2
password=$(docker exec "$3-sonarqube-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "$user" "$url/api/$path" "$@"
}
login() {
  user=$1
  # The generated password is set right after the first start.
  for _ in $(seq 30); do
    api authentication/validate 2>/dev/null | jq -e .valid >/dev/null && return
    sleep 2
  done
  echo "cannot log in" >&2
  exit 1
}
issue() { api "issues/search?components=kept&additionalFields=comments" | jq -ce '.issues[0] // empty'; }
case $1 in
seed)
  login "admin:$password"
  api v2/users-management/users -H "Content-Type: application/json" --data '{"login": "keeper", "name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  api projects/create -d project=kept -d "name=Kept project" >/dev/null
  token=$(api user_tokens/generate -d name=kept | jq -re .token)
  printf 'def kept(value):\n    if value == value:\n        return "Kept text"\n    return value\n' | docker exec -i "$3-sonarqube-1" sh -c 'mkdir -p /tmp/kept && cat >/tmp/kept/kept.py'
  jq -n --arg token "$token" '{scannerProperties: ({"sonar.host.url": "http://127.0.0.1:9000", "sonar.token": $token, "sonar.projectKey": "kept", "sonar.projectBaseDir": "/tmp/kept",
    "sonar.sources": ".", "sonar.scm.disabled": "true", "sonar.userHome": "/tmp/kept-home"} | to_entries)}' |
    docker exec -i "$3-sonarqube-1" sh -c 'java -jar /opt/sonarqube/lib/scanner/*.jar' >&2
  for _ in $(seq 60); do
    api "ce/component?component=kept" | jq -e '.queue == [] and .current.status == "SUCCESS"' >/dev/null && break
    sleep 2
  done
  api issues/add_comment -d "issue=$(issue | jq -re .key)" -d "text=Kept comment" >/dev/null
  ;;
verify)
  login "keeper:Kept-by-Deplo-2026"
  issue | jq -e '.component == "kept:kept.py" and any(.comments[]; .markdown == "Kept comment")' >/dev/null || { echo "the issue is gone, or its comment: $(issue)" >&2; exit 1; }
  api "measures/component?component=kept&metricKeys=ncloc" | jq -e '.component.name == "Kept project" and .component.measures[0].value == "4"' >/dev/null || { echo "the measures are gone" >&2; exit 1; }
  api "sources/raw?key=kept:kept.py" | grep -q "Kept text" || { echo "the scanned code is gone" >&2; exit 1; }
  ;;
esac
