#!/bin/sh
# An account, a repository with a file and an issue, through the app's own command and API.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: token ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() {
  token=$(curl -fsS -m 30 -u keeper:Kept-by-Deplo-2026 -H "Content-Type: application/json" "$url/api/v1/users/keeper/tokens" --data "{\"name\": \"kept-$(date +%s%N)\"}" | jq -re .sha1) ||
    { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  # The page to sign up asks to read an image: the app's own command does not.
  docker exec -u git -e USER=git "$3-gogs-1" /app/gogs/gogs admin create-user --name keeper --email keeper@example.com --password Kept-by-Deplo-2026 --admin >&2
  login
  api user/repos --data '{"name": "kept", "private": true, "auto_init": true, "readme": "Default"}' >/dev/null
  api repos/keeper/kept/contents/kept.txt -X PUT --data "{\"message\": \"Kept commit\", \"content\": \"$(printf 'Kept file' | base64)\"}" >/dev/null
  api repos/keeper/kept/issues --data '{"title": "Kept issue", "body": "Kept text"}' >/dev/null
  ;;
verify)
  login
  api repos/keeper/kept/contents/kept.txt | jq -e '(.content | gsub("\\s"; "") | @base64d) == "Kept file"' >/dev/null || { echo "the repository is gone" >&2; exit 1; }
  api repos/keeper/kept/issues/1 | jq -e '.title == "Kept issue" and .body == "Kept text"' >/dev/null || { echo "the issue is gone" >&2; exit 1; }
  ;;
esac
