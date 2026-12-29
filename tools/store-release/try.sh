#!/bin/sh
# try.sh <template>...: tests the working copy's template, plan.json and check.sh on GitHub before they reach main,
# waits, and prints what each app did. Needs gh, signed in with write access. try.sh <run id> only waits and prints.
set -eu
cd "$(dirname "$0")/../.."
[ $# -gt 0 ] || { echo "usage: try.sh <template>... | <run id>" >&2; exit 2; }
# GitHub allows 5000 calls an hour for everything a person runs: ask rarely.
api="repos/{owner}/{repo}/actions"
run=$(echo "$1" | grep -E '^[0-9]{9,}$') || run=
if [ -z "$run" ]; then
  name="$1 $# $(date +%s)-$$"
  for app in "$@"; do set -- "$@" "releases/$app" "templates/$app"; shift; done
  files=$(find "$@" -name plan.json -o -name check.sh -o -name docker-compose.yml -o -name template.toml -o -name meta.json |
    grep -vE '^releases/[^/]+/[^/]+/[0-9]' | sort | tar cz -T - | base64 -w 0)
  [ ${#files} -lt 65000 ] || { echo "too many apps for one run: split them" >&2; exit 2; }
  printf '%s' "$files" | gh workflow run try-releases.yml --ref main -f "name=$name" -F files=@-
  while [ -z "$run" ]; do
    sleep 10
    run=$(gh api "$api/workflows/try-releases.yml/runs?per_page=50" -q ".workflow_runs[] | select(.display_title == \"Try $name\") | .id") || run=
  done
fi
echo "run $run"
while [ "$(gh api "$api/runs/$run" -q .status)" != completed ]; do sleep 60; done
# Only the lines of the tool: its result for each app, and at the end why one failed.
for job in $(gh api "$api/runs/$run/jobs?per_page=100" -q '.jobs[].id'); do
  log=$(gh api "$api/jobs/$job/logs" | cut -c30-)
  printf '%s\n' "$log" | grep -v ': at release ' | grep -E '^  (passed|failed)| release [0-9]+ \(|refused:|^sh |^[a-z0-9/-]+ release [0-9]+: ' || true
  printf '%s\n' "$log" | sed -n '/release [0-9]*: /,/^##\[error\]/p' | cut -c1-500 | head -n 90
done
gh api "$api/runs/$run" -q .conclusion
