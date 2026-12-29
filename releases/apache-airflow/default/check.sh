#!/bin/sh
# A workflow of the user, its run with the log, a variable and a connection with its password, through the app's own API.
set -eu
password=$(docker exec "$3-apache-airflow-1" printenv AIRFLOW_ADMIN_PASSWORD)
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer $token" -H "Content-Type: application/json" "$url/api/v2/$path" "$@"
}
token=$(curl -fsS -m 60 -H "Content-Type: application/json" "$url/auth/token" --data "{\"username\": \"admin\", \"password\": \"$password\"}" | jq -re .access_token) ||
  { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api variables --data '{"key": "kept", "value": "Kept text"}' >/dev/null
  api connections --data '{"connection_id": "kept", "conn_type": "http", "host": "kept.example.com", "login": "keeper", "password": "Kept-by-Deplo-2026"}' >/dev/null
  docker exec -i "$3-apache-airflow-1" sh -c 'cat >/opt/airflow/dags/kept.py' <<'PY'
from airflow.sdk import dag, task

@dag(dag_id="kept")
def kept():
    @task
    def say():
        print("Kept log")
    say()

kept()
PY
  # The folder is looked at only every few minutes, unless it is asked.
  for _ in $(seq 6); do
    said=$(docker exec "$3-apache-airflow-1" airflow dags reserialize --bundle-name dags-folder 2>&1) || true
    api dags/kept >/dev/null 2>&1 && break
    sleep 5
  done
  api dags/kept >/dev/null || { echo "the workflow is not read: $said" | tail -n 15 >&2; exit 1; }
  api dags/kept -X PATCH --data '{"is_paused": false}' >/dev/null
  api dags/kept/dagRuns --data '{"dag_run_id": "kept", "logical_date": null}' >/dev/null
  for _ in $(seq 60); do
    [ "$(api dags/kept/dagRuns/kept | jq -r .state)" != success ] || break
    sleep 2
  done
  ;;
verify)
  api variables/kept | jq -e '.value == "Kept text"' >/dev/null || { echo "the variable is gone" >&2; exit 1; }
  # The API never shows a password: the command line reads it with the key.
  docker exec "$3-apache-airflow-1" airflow connections get kept -o json 2>/dev/null | jq -e '.[0].password == "Kept-by-Deplo-2026"' >/dev/null ||
    { echo "the connection or its password is gone" >&2; exit 1; }
  api dags/kept/dagRuns/kept | jq -e '.state == "success"' >/dev/null || { echo "the run is gone" >&2; exit 1; }
  api dags/kept/dagRuns/kept/taskInstances/say/logs/1 -H "Accept: application/json" | grep -q "Kept log" || { echo "the log of the run is gone" >&2; exit 1; }
  docker exec "$3-apache-airflow-1" test -s /opt/airflow/dags/kept.py || { echo "the workflow is gone" >&2; exit 1; }
  ;;
esac
