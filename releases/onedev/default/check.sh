#!/bin/sh
# A project with a file in its repository, an issue that holds an access token, and a comment, through the app's own API.
set -eu
url=$2
login=admin:$(docker exec "$3-onedev-1" printenv initial_password)
out=$(mktemp)
trap 'rm -f "$out"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -u "$login" -H "Content-Type: application/json" "$url/~api/$path" "$@" >"$out" || { cat "$out" >&2; return 1; }
  cat "$out"
}
user=$(api users/me | jq -re .id) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  project=$(api projects --data '{"name": "kept", "description": "Kept project", "codeManagement": true, "issueManagement": true, "gitPackConfig": {}, "codeIndexingSetting": {}}')
  api "repositories/$project/files/main/kept.txt" --data "{\"@type\": \"FileCreateOrUpdateRequest\", \"commitMessage\": \"Kept commit\", \"base64Content\": \"$(printf 'Kept file' | base64)\"}" >/dev/null
  token=$(api access-tokens --data "{\"description\": \"Kept token\", \"ownerId\": $user, \"hasOwnerPermissions\": true}" | jq -re '.value // .token')
  issue=$(api issues --data "{\"projectId\": $project, \"title\": \"Kept issue\", \"description\": \"$token\", \"iterationIds\": [], \"fields\": {\"Type\": \"Task\", \"Priority\": \"Normal\"}}")
  api issue-comments --data "{\"issueId\": $issue, \"userId\": $user, \"content\": \"Kept comment\"}" >/dev/null
  ;;
verify)
  project=$(api projects/ids/kept) || { echo "the project is gone" >&2; exit 1; }
  issue=$(api "issues?offset=0&count=10" | jq -ce '.[] | select(.title == "Kept issue")') || { echo "the issue is gone" >&2; exit 1; }
  api "issues/$(echo "$issue" | jq .id)/comments" | jq -e 'any(.[]; .content == "Kept comment")' >/dev/null || { echo "the comment is gone" >&2; exit 1; }
  token=$(echo "$issue" | jq -r .description)
  curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/~api/repositories/$project/files?revision=main&file=kept.txt" | jq -r .base64Content | base64 -d | grep -qx "Kept file" ||
    { echo "the file or the access token is gone" >&2; exit 1; }
  # What git clone asks for first.
  curl -fsS -m 60 -u "$login" "$url/kept/info/refs?service=git-upload-pack" | grep -aq refs/heads/main || { echo "the repository cannot be cloned" >&2; exit 1; }
  ;;
esac
