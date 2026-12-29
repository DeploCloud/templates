#!/bin/sh
# A workflow that waits for its worker, with a signal it was sent, and a schedule, through the API of the web page.
set -eu
password=$(docker exec "$3-temporal-gateway-1" printenv TEMPORAL_UI_PASSWORD)
url=$2/api/v1/namespaces/default
api() {
  path=$1
  shift
  curl -fsS -m 30 -u "admin:$password" -H "Content-Type: application/json" "$url/$path" "$@"
}
text() { printf '{"payloads": [{"metadata": {"encoding": "anNvbi9wbGFpbg=="}, "data": "%s"}]}' "$(printf '"%s"' "$1" | base64)"; }
# The namespace comes a moment after the app.
for _ in $(seq 30); do
  api workflows >/dev/null 2>&1 && break
  sleep 2
done
case $1 in
seed)
  api workflows/kept-workflow --data "{\"workflowType\": {\"name\": \"Kept\"}, \"taskQueue\": {\"name\": \"kept\"}, \"input\": $(text "Kept text")}" >/dev/null
  api workflows/kept-workflow/signal/kept --data "{\"input\": $(text "Kept signal")}" >/dev/null
  api schedules/kept-schedule --data '{"requestId": "kept", "schedule": {
    "spec": {"interval": [{"interval": "86400s"}]}, "state": {"paused": true, "notes": "Kept note"},
    "action": {"startWorkflow": {"workflowId": "kept-scheduled", "workflowType": {"name": "Kept"}, "taskQueue": {"name": "kept"}}}
  }}' >/dev/null
  ;;
verify)
  api workflows/kept-workflow | jq -e '.workflowExecutionInfo | .status == "WORKFLOW_EXECUTION_STATUS_RUNNING" and .type.name == "Kept"' >/dev/null || { echo "the workflow is gone" >&2; exit 1; }
  history=$(api workflows/kept-workflow/history)
  for text in "Kept text" "Kept signal"; do
    echo "$history" | grep -q "$(printf '"%s"' "$text" | base64)" || { echo "the workflow lost its $text: $history" >&2; exit 1; }
  done
  api schedules/kept-schedule | jq -e '.schedule | .state.notes == "Kept note" and .action.startWorkflow.workflowId == "kept-scheduled"' >/dev/null || { echo "the schedule is gone" >&2; exit 1; }
  ;;
esac
