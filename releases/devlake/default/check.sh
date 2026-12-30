#!/bin/sh
# A project with its webhook, a deployment sent to it and a finished run with its logs, a GitLab connection with its token,
# and a dashboard. GitLab is a container of this script: it answers only to its token.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"; docker rm -f "$3-kept-gitlab" >/dev/null 2>&1 || true' EXIT
secret() { docker inspect "$3-$1-1" | jq -r '.[0].Config.Env[]' | sed -n "s/^$2=//p"; }
admin=admin:$(secret devlake-ui ADMIN_PASS "$3")
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "$admin" "$url/api/$path" "$@"
}
json() { api "$@" -H "Content-Type: application/json"; }
board() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "Content-Type: application/json" "$url/grafana/$path" "$@"
}
deployment() {
  jq -n --arg id "$1" --arg title "$2" '{startedDate: "2026-01-04T10:00:00+00:00", finishedDate: "2026-01-04T10:05:00+00:00"} as $time |
    $time + {id: $id, displayTitle: $title, result: "SUCCESS", deploymentCommits: [$time + {repoUrl: "https://git.example.com/kept", commitSha: "015e3d3b480e417aede5a1293bd61de9b0fd051d"}]}'
}
docker run -d --name "$3-kept-gitlab" --network "$3_default" --network-alias kept-gitlab node:24-alpine node -e '
const answers = { "/user": { id: 1, name: "Keeper" }, "/version": { version: "18.0.0", revision: "kept" }, "/projects": [] };
require("http").createServer((request, response) => {
  const answer = answers[request.url.split("?")[0].replace("/api/v4", "")];
  response.writeHead(request.headers.authorization !== "Bearer Kept-secret-2026" ? 401 : answer ? 200 : 404, { "Content-Type": "application/json" });
  response.end(JSON.stringify(answer ?? {}));
}).listen(8080, () => console.log("ready"))' >/dev/null
for _ in $(seq 60); do
  docker logs "$3-kept-gitlab" 2>&1 | grep -q ready && break
  sleep 1
done
# The first visit starts the database's setup.
for _ in $(seq 60); do
  [ "$1" != seed ] || api proceed-db-migration -o /dev/null 2>/dev/null || true
  api projects -o /dev/null 2>/dev/null && break
  sleep 2
done
for _ in $(seq 60); do
  board login -o /dev/null --data "$(jq -n --arg password "$(secret devlake-grafana GF_SECURITY_ADMIN_PASSWORD "$3")" '{user: "admin", password: $password}')" 2>/dev/null &&
    board api/datasources/uid/devlake-mysql-api -o /dev/null 2>/dev/null && break
  sleep 2
done
case $1 in
seed)
  hook=$(json plugins/webhook/connections --data '{"name": "Kept hook"}')
  id=$(echo "$hook" | jq -re .id)
  # Its key is shown once: the project's text keeps it.
  project=$(json projects --data "$(echo "$hook" | jq '{name: "Kept project", description: "Kept text \(.apiKey.apiKey)", metrics: [{pluginName: "dora", pluginOption: {}, enable: true}]}')")
  plan=$(echo "$project" | jq -re .blueprint.id)
  json "blueprints/$plan" -o /dev/null -X PATCH --data "{\"connections\": [{\"pluginName\": \"webhook\", \"connectionId\": $id}]}"
  deployment kept-1 "Kept deployment" | json "plugins/webhook/connections/$id/deployments" -o /dev/null --data-binary @-
  json plugins/gitlab/connections -o /dev/null --data '{"name": "Kept GitLab", "endpoint": "http://kept-gitlab:8080/api/v4/", "token": "Kept-secret-2026", "proxy": "", "rateLimitPerHour": 0}'
  run=$(json "blueprints/$plan/trigger" --data '{}' | jq -re .id)
  for _ in $(seq 60); do
    status=$(api "pipelines/$run" | jq -r .status)
    case $status in TASK_COMPLETED | TASK_FAILED | TASK_PARTIAL) break ;; esac
    sleep 2
  done
  [ "$status" = TASK_COMPLETED ] || { echo "the run ends as $status: $(api "pipelines/$run")" >&2; exit 1; }
  board api/dashboards/db -o /dev/null --data '{"dashboard": {"uid": "kept", "title": "Kept dashboard", "panels": []}, "overwrite": false}'
  ;;
verify)
  project=$(api projects/Kept%20project) || { echo "the project is gone" >&2; exit 1; }
  key=$(echo "$project" | jq -re '.description | select(startswith("Kept text ")) | ltrimstr("Kept text ")') || { echo "the project lost its text" >&2; exit 1; }
  id=$(api plugins/webhook/connections | jq -re '.[] | select(.name == "Kept hook") | .id') || { echo "the webhook is gone" >&2; exit 1; }
  # Its key opens it from outside, without the admin's password.
  deployment later-1 "Later deployment" | curl -fsS -m 60 -o /dev/null -H "Authorization: Bearer $key" -H "Content-Type: application/json" "$url/api/rest/plugins/webhook/connections/$id/deployments" --data-binary @- ||
    { echo "the webhook refuses its key" >&2; exit 1; }
  run=$(api "blueprints/$(echo "$project" | jq -re .blueprint.id)/pipelines" | jq -re '.pipelines[] | select(.status == "TASK_COMPLETED") | .id' | tail -n 1) || { echo "the run is gone" >&2; exit 1; }
  api "pipelines/$run/logging.tar.gz" | tar tz | grep -q '\.log$' || { echo "the logs of the run are gone" >&2; exit 1; }
  gitlab=$(api plugins/gitlab/connections | jq -re '.[] | select(.name == "Kept GitLab") | .id') || { echo "the GitLab connection is gone" >&2; exit 1; }
  json "plugins/gitlab/connections/$gitlab/test" --data '{}' | jq -e .success >/dev/null || { echo "its token is gone" >&2; exit 1; }
  board api/dashboards/uid/kept | jq -e '.dashboard.title == "Kept dashboard"' >/dev/null || { echo "the dashboard is gone" >&2; exit 1; }
  # The dashboards read the same data.
  board api/ds/query --data '{"from": "now-1h", "to": "now", "queries": [{"refId": "A", "datasource": {"uid": "devlake-mysql-api"}, "format": "table", "rawSql": "select display_title, result from cicd_deployments"}]}' |
    jq -e 'any(.. | strings; . == "Kept deployment")' >/dev/null || { echo "the deployment is gone" >&2; exit 1; }
  ;;
esac
