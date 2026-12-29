#!/bin/sh
# The first account and a page the app archived, with its tag, through the app's own API. The page is served in the app's container.
set -eu
url=$2
box=$3-archivebox-1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
touch "$work/jar"
# curl keeps no Secure cookies over plain http, so this does.
web() {
  path=$1
  shift
  curl -fsS -m 60 -D "$work/head" -H "Cookie: $(tr '\n' ' ' <"$work/jar")" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Referer: https://app.example.com/admin/login/" "$url/$path" "$@"
  tr -d '\r' <"$work/head" | awk 'tolower($1) == "set-cookie:" {print $2}' | cat - "$work/jar" | awk -F= '!seen[$1]++' >"$work/new"
  mv "$work/new" "$work/jar"
}
api() {
  path=$1
  shift
  web "api/v1/$path" -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$@"
}
login() {
  token=$(api auth/get_api_token --data '{"username": "keeper", "password": "Kept-by-Deplo-2026"}' | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
}
snapshot() {
  id=$(api "core/snapshots?limit=10" | jq -re '.items[] | select(.url == "http://127.0.0.1:9999/kept.html" and (.tags | index("Kept tag"))) | .id') || return 1
  api "core/snapshot/$id?with_archiveresults=true"
}
case $1 in
seed)
  form=$(web admin/login/ | sed -n 's/.*name="csrfmiddlewaretoken" value="\([^"]*\)".*/\1/p' | head -n 1)
  web admin/login/ -o /dev/null -d "csrfmiddlewaretoken=$form" -d username=keeper -d password1=Kept-by-Deplo-2026 -d password2=Kept-by-Deplo-2026
  login
  docker exec -d "$box" sh -c 'mkdir -p /tmp/kept && cd /tmp/kept && echo "<title>Kept page</title><p>Kept text</p>" >kept.html && exec timeout 200 /venv/bin/python -m http.server -b 127.0.0.1 9999'
  api cli/add --data '{"urls": ["http://127.0.0.1:9999/kept.html"], "tag": "Kept tag", "plugins": "wget,title"}' >"$work/add"
  for _ in $(seq 40); do
    snapshot 2>/dev/null >"$work/snapshot" && jq -e '.status == "sealed"' "$work/snapshot" >/dev/null && exit 0
    sleep 4
  done
  echo "it did not archive the page: $(cat "$work/add" "$work/snapshot")" >&2
  exit 1
  ;;
verify)
  login
  snapshot >"$work/snapshot" || { echo "the archived page is gone" >&2; exit 1; }
  form=$(web admin/login/ | sed -n 's/.*name="csrfmiddlewaretoken" value="\([^"]*\)".*/\1/p' | head -n 1)
  web admin/login/ -o /dev/null -d "csrfmiddlewaretoken=$form" -d username=keeper -d password=Kept-by-Deplo-2026
  file=$(jq -re '.archiveresults[] | select(.plugin == "wget" and .status == "succeeded") | .output_files | keys[] | select(endswith("kept.html"))' "$work/snapshot" | head -n 1) ||
    { echo "the page has no copy: $(cat "$work/snapshot")" >&2; exit 1; }
  web "snapshot/$(jq -r .id "$work/snapshot")/wget/$file" -L | grep -q "Kept text" || { echo "the copy lost its content" >&2; exit 1; }
  ;;
esac
