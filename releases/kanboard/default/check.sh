#!/bin/sh
# A user, a project of theirs, and a task with a file, through the app's own API.
set -eu
url=$2
who=keeper:Kept-by-Deplo-2026
api() {
  curl -fsS -m 30 -u "$who" -H "Content-Type: application/json" "$url/jsonrpc.php" --data "{\"jsonrpc\": \"2.0\", \"id\": 1, \"method\": \"$1\", \"params\": ${2:-[]}}" |
    jq -ce 'if .error then error(.error.message) else .result end'
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -u admin:admin "$url/jsonrpc.php" --data '{"jsonrpc": "2.0", "id": 1, "method": "getMe"}')" = 401 ] ||
  { echo "it still takes admin as the password" >&2; exit 1; }
case $1 in
seed)
  who=admin:$(docker exec "$3-kanboard-1" printenv ADMIN_PASSWORD)
  api createUser '{"username": "keeper", "password": "Kept-by-Deplo-2026", "name": "Kept keeper"}' >/dev/null
  who=keeper:Kept-by-Deplo-2026
  project=$(api createMyPrivateProject '{"name": "Kept project"}')
  task=$(api createTask "{\"title\": \"Kept task\", \"project_id\": $project, \"description\": \"Kept text\"}")
  api createTaskFile "{\"project_id\": $project, \"task_id\": $task, \"filename\": \"kept.txt\", \"blob\": \"$(printf 'Kept file' | base64)\"}" >/dev/null
  ;;
verify)
  project=$(api getMyProjects | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone, or its owner cannot log in" >&2; exit 1; }
  task=$(api getAllTasks "{\"project_id\": $project}" | jq -re '.[] | select(.title == "Kept task" and .description == "Kept text") | .id') || { echo "the task is gone" >&2; exit 1; }
  file=$(api getAllTaskFiles "{\"task_id\": $task}" | jq -re '.[] | select(.name == "kept.txt") | .id') || { echo "the file is gone from the task" >&2; exit 1; }
  [ "$(api downloadTaskFile "[$file]" | jq -r . | base64 -d)" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  ;;
esac
