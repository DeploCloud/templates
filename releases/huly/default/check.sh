#!/bin/sh
# An account with a workspace, an issue, its attached file and its place in the search, through the app's own API.
set -eu
url=$2
rpc() {
  answer=$(curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/_accounts" --data "{\"method\": \"$1\", \"params\": $2}")
  echo "$answer" | jq -ce 'select(.error == null) | .result' || { echo "$1: $answer" >&2; return 1; }
}
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/_transactor/api/v1/$path/$space" "$@"
}
tx() {
  api tx --data "{\"_id\": \"$1\", \"_class\": \"core:class:TxCreateDoc\", \"space\": \"core:space:Tx\", \"objectSpace\": \"tracker:project:DefaultProject\",
    \"modifiedOn\": $(date +%s)000, \"modifiedBy\": \"$social\", \"createdBy\": \"$social\", $2}" >/dev/null
}
enter() {
  info=$(rpc selectWorkspace "{\"workspaceUrl\": \"$1\", \"kind\": \"external\"}")
  token=$(echo "$info" | jq -re .token)
  space=$(echo "$info" | jq -re .workspace)
}
find() { api find-all --data "{\"_class\": \"$1\", \"query\": {\"_id\": \"$2\"}, \"options\": {}}" | jq -ce '(.value? // .)[0]'; }
issue=6570745f6b6570745f000001
file=6570745f6b6570745f000002
case $1 in
seed)
  login=$(rpc signUp '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "firstName": "Keeper", "lastName": "Deplo"}')
  token=$(echo "$login" | jq -re .token)
  social=$(echo "$login" | jq -re .socialId)
  created=$(rpc createWorkspace '{"workspaceName": "Kept workspace"}' | jq -re .workspaceUrl)
  # A new workspace takes a minute to fill.
  for _ in $(seq 80); do
    [ "$(rpc getUserWorkspaces '{}' | jq -r '.[0] | .mode // .status.mode')" != active ] || break
    sleep 2
  done
  enter "$created"
  tx 6570745f6b6570745f000003 "\"objectId\": \"$issue\", \"objectClass\": \"tracker:class:Issue\", \"attachedTo\": \"tracker:ids:NoParent\", \"attachedToClass\": \"tracker:class:Issue\",
    \"collection\": \"subIssues\", \"attributes\": {\"title\": \"Kept issue\", \"description\": null, \"assignee\": null, \"component\": null, \"milestone\": null, \"number\": 1,
    \"status\": \"tracker:status:Backlog\", \"priority\": 0, \"rank\": \"0|hzzzzz:\", \"comments\": 0, \"subIssues\": 0, \"dueDate\": null, \"parents\": [], \"childInfo\": [],
    \"remainingTime\": 0, \"estimation\": 0, \"reportedTime\": 0, \"reports\": 0, \"relations\": [], \"kind\": \"tracker:taskTypes:Issue\", \"identifier\": \"TSK-1\"}"
  blob=$(printf 'Kept file' | curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/files/$space" -F "file=@-;filename=kept.txt;type=text/plain" | jq -re '.[0].id')
  tx 6570745f6b6570745f000004 "\"objectId\": \"$file\", \"objectClass\": \"attachment:class:Attachment\", \"attachedTo\": \"$issue\", \"attachedToClass\": \"tracker:class:Issue\",
    \"collection\": \"attachments\", \"attributes\": {\"name\": \"kept.txt\", \"file\": \"$blob\", \"type\": \"text/plain\", \"size\": 9, \"lastModified\": 1735689600000}"
  ;;
verify)
  token=$(rpc login '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
  kept=$(rpc getUserWorkspaces '{}' | jq -re '.[] | select(.name == "Kept workspace") | .url') || { echo "the workspace is gone" >&2; exit 1; }
  enter "$kept"
  find tracker:class:Issue "$issue" | jq -e '.title == "Kept issue" and .attachments == 1' >/dev/null || { echo "the issue is gone: $(find tracker:class:Issue "$issue")" >&2; exit 1; }
  blob=$(find attachment:class:Attachment "$file" | jq -re .file) || { echo "its attachment is gone" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/files/$space/kept.txt?file=$blob&workspace=$space")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  for _ in $(seq 30); do
    found=$(curl -fsS -m 60 -H "Authorization: Bearer $token" "$url/_transactor/api/v1/search-fulltext/$space?query=Kept&limit=20")
    ! echo "$found" | jq -e --arg id "$issue" 'any(.docs[]?; .id == $id)' >/dev/null || exit 0
    sleep 2
  done
  echo "the search does not find the issue: $found" >&2
  exit 1
  ;;
esac
