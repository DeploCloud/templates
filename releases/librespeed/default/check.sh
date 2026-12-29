#!/bin/sh
# A speed test's result, seen by the administrator, and the link it was shared with, through the app's own API.
set -eu
url=$2
password=$(docker exec "$3-librespeed-1" printenv PASSWORD)
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
result() {
  curl -fsS -m 30 "$url/results/telemetry.php" -F 'ispinfo={"processedString": "Kept network"}' -F "extra=$1" -F dl=123.45 -F ul=67.89 -F ping=1.23 -F jitter=0.45 -F log= |
    sed -n 's/^id //p'
}
case $1 in
seed)
  id=$(result "Kept test")
  [ -n "$id" ] || { echo "the result was not saved" >&2; exit 1; }
  result "Kept link $id." >/dev/null
  ;;
verify)
  curl -fsS -m 30 -o /dev/null -c "$jar" "$url/results/stats.php?op=login" --data-urlencode "password=$password"
  stats=$(curl -fsS -m 30 -b "$jar" "$url/results/stats.php")
  echo "$stats" | grep -q "Kept test" || { echo "the result is gone" >&2; exit 1; }
  id=$(echo "$stats" | sed -n 's/.*Kept link \([^.]*\)[.].*/\1/p')
  curl -fsS -m 30 "$url/results/json.php?id=$id" | jq -e '(.download | tonumber | floor) == 123 and (.upload | tonumber | floor) == 67' >/dev/null ||
    { echo "its link does not work any more" >&2; exit 1; }
  ;;
esac
