#!/bin/sh
# try.sh <template>...: tests the working copy's plan.json and check.sh on GitHub before they reach main,
# waits, and prints what each app did. Needs gh, signed in with write access.
set -eu
cd "$(dirname "$0")/../.."
[ $# -gt 0 ] || { echo "usage: try.sh <template>..." >&2; exit 2; }
for app in "$@"; do set -- "$@" "releases/$app"; shift; done
name="$(basename "$1") $# $(date +%s)-$$"
files=$(find "$@" -name plan.json -o -name check.sh | sort | tar cz -T - | base64 -w 0)
[ ${#files} -lt 65000 ] || { echo "too many apps for one run: split them" >&2; exit 2; }
printf '%s' "$files" | gh workflow run try-releases.yml --ref main -f "name=$name" -F files=@-
run=
while [ -z "$run" ]; do
  sleep 5
  run=$(gh run list -w try-releases.yml -L 30 --json databaseId,displayTitle -q ".[] | select(.displayTitle == \"Try $name\") | .databaseId")
done
echo "run $run"
while [ "$(gh run view "$run" --json status -q .status)" != completed ]; do sleep 15; done
# Only the lines of the tool: its result for each app, and at the end why one failed.
for job in $(gh run view "$run" --json jobs -q '.jobs[].databaseId'); do
  gh api "repos/{owner}/{repo}/actions/jobs/$job/logs" | cut -c30- | grep -v ': at release ' | grep -E '^  (passed|failed)| release [0-9]+ \(|refused:|^sh |^[a-z0-9/-]+ release [0-9]+: ' || true
  gh api "repos/{owner}/{repo}/actions/jobs/$job/logs" | cut -c30- | sed -n '/release [0-9]*: /,/^##\[error\]/p' | cut -c1-500 | head -n 90
done
gh run view "$run" --json conclusion -q .conclusion
