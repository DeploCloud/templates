#!/bin/sh
# A pipeline with a secret variable that ran on the agent, and the file it made. It runs again after the update: the
# server must still read the secret, and the agent must still be trusted.
set -eu
url=$2
password=$(docker exec "$3-gocd-auth-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 60 -u "admin:$password" -H "Accept: application/vnd.go.cd+json" "$url/go/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
last() { api api/pipelines/kept/history | jq -re '.pipelines[0].counter // 0'; }
result() { api api/pipelines/kept/history | jq -r --argjson run "$1" '.pipelines[] | select(.counter == $run) | .stages[0].result // empty'; }
file() { api "files/kept/$1/kept/1/kept/kept.txt"; }
runs() {
  before=$(last)
  json api/pipelines/kept/schedule -H "X-GoCD-Confirm: true" --data '{}' >/dev/null
  for _ in $(seq 100); do
    case $(result $((before + 1))) in Passed) return ;; Failed | Cancelled) break ;; esac
    sleep 2
  done
  echo "the pipeline does not run: $(api api/pipelines/kept/history | jq -c '.pipelines[0]') $(api api/agents | jq -c '[._embedded.agents[] | {agent_config_state, agent_state}]')" >&2
  exit 1
}
case $1 in
seed)
  # The code it builds: a repository both the server and the agent can read.
  docker exec -u go "$3-gocd-1" sh -c 'cd /godata && git init -q kept && cd kept && git -c user.name=Keeper -c user.email=keeper@example.com commit -q --allow-empty -m "Kept commit"'
  docker exec -u go "$3-gocd-1" tar c -C /godata kept | docker exec -i -u go "$3-gocd-agent-1" tar x -C /godata
  for _ in $(seq 60); do
    agent=$(api api/agents | jq -re '._embedded.agents[0].uuid') && break
    sleep 2
  done
  json "api/agents/$agent" -X PATCH --data '{"agent_config_state": "Enabled"}' >/dev/null
  branch=$(docker exec -u go "$3-gocd-1" git -C /godata/kept branch --show-current)
  json api/admin/pipelines --data "{\"group\": \"kept\", \"pipeline\": {
    \"name\": \"kept\", \"label_template\": \"\${COUNT}\",
    \"environment_variables\": [{\"name\": \"KEPT_SECRET\", \"secure\": true, \"value\": \"Kept-by-Deplo-2026\"}],
    \"materials\": [{\"type\": \"git\", \"attributes\": {\"url\": \"/godata/kept\", \"branch\": \"$branch\"}}],
    \"stages\": [{\"name\": \"kept\", \"jobs\": [{
      \"name\": \"kept\", \"tasks\": [{\"type\": \"exec\", \"attributes\": {\"command\": \"sh\", \"arguments\": [\"-c\", \"echo \$KEPT_SECRET >kept.txt\"]}}],
      \"artifacts\": [{\"type\": \"build\", \"source\": \"kept.txt\", \"destination\": \"\"}]
    }]}]
  }}" >/dev/null
  runs
  ;;
verify)
  [ "$(result 1)" = Passed ] || { echo "the pipeline or its first run is gone" >&2; exit 1; }
  [ "$(file 1)" = Kept-by-Deplo-2026 ] || { echo "the file it made is gone" >&2; exit 1; }
  runs
  [ "$(file "$(last)")" = Kept-by-Deplo-2026 ] || { echo "the pipeline lost its secret" >&2; exit 1; }
  ;;
esac
