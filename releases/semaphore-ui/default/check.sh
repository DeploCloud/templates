#!/bin/sh
# A project with a stored secret and a task that opens it, run once, through the app's own API.
set -eu
url=$2
container=$3-semaphore-1
password=$(docker exec "$container" printenv SEMAPHORE_ADMIN_PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 30 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
jq -n --arg password "$password" '{auth: "admin", $password}' | api auth/login --data @- || { echo "cannot log in" >&2; exit 1; }
output() { api "project/$project/tasks/$1/raw_output"; }
run() {
  task=$(api "project/$project/tasks" --data "{\"template_id\": $1}" | jq -re .id)
  for _ in $(seq 40); do
    case $(api "project/$project/tasks/$task" | jq -r .status) in
    success) break ;;
    error | stopped) break ;;
    esac
    sleep 2
  done
  output "$task" | grep -q "Kept secret opened" || { echo "the task does not open the secret: $(output "$task")" >&2; exit 1; }
}
case $1 in
seed)
  docker exec "$container" sh -c 'mkdir -p /var/lib/semaphore/kept && cat >/var/lib/semaphore/kept/kept.sh <<"END"
[ "$KEPT_SECRET" = kept-secret ] && echo "Kept secret opened"
END'
  project=$(api projects --data '{"name": "Kept project"}' | jq -re .id)
  key=$(api "project/$project/keys" | jq -re '.[0].id')
  repository=$(api "project/$project/repositories" --data "{\"name\": \"Kept scripts\", \"project_id\": $project, \"git_url\": \"/var/lib/semaphore/kept\", \"git_branch\": \"main\", \"ssh_key_id\": $key}" | jq -re .id)
  environment=$(api "project/$project/environment" --data "{\"name\": \"Kept variables\", \"project_id\": $project, \"json\": \"{}\", \"env\": \"{}\",
    \"secrets\": [{\"type\": \"env\", \"name\": \"KEPT_SECRET\", \"secret\": \"kept-secret\", \"operation\": \"create\"}]}" | jq -re .id)
  template=$(api "project/$project/templates" --data "{\"name\": \"Kept task\", \"project_id\": $project, \"app\": \"bash\", \"playbook\": \"kept.sh\",
    \"repository_id\": $repository, \"environment_id\": $environment, \"environment_ids\": [$environment]}" | jq -re .id)
  run "$template"
  ;;
verify)
  project=$(api projects | jq -re '.[] | select(.name == "Kept project") | .id') || { echo "the project is gone" >&2; exit 1; }
  template=$(api "project/$project/templates" | jq -re '.[] | select(.name == "Kept task") | .id') || { echo "the task is gone" >&2; exit 1; }
  old=$(api "project/$project/tasks" | jq -re 'last.id') || { echo "the task's history is gone" >&2; exit 1; }
  output "$old" | grep -q "Kept secret opened" || { echo "the old run lost its output" >&2; exit 1; }
  run "$template"
  ;;
esac
