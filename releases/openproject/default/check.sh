#!/bin/sh
# A project with a work package, a comment and an attached file, by the administrator with a password of their own.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
: >"$work/jar"
# Kept by hand: curl drops cookies marked secure over plain http.
web() {
  path=$1
  shift
  code=0
  curl --fail-with-body -sS -m 60 -D "$work/head" -H "Cookie: $(tr '\n' ';' <"$work/jar")" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Origin: https://app.example.com" "$url/$path" "$@" || code=$?
  sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p' "$work/head" | tr -d '\r' | cat "$work/jar" - | awk -F= '{ all[$1] = $0 } END { for (name in all) print all[name] }' >"$work/new"
  mv "$work/new" "$work/jar"
  return $code
}
api() {
  path=$1
  shift
  web "api/v3/$path" -H "Sec-Fetch-Site: same-origin" -H "X-CSRF-Token: $csrf" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
# The page's own token, which every form sends back.
csrf() { csrf=$(grep -o '<meta name="csrf-token" content="[^"]*"' "$work/page" | sed 's/.*content="//; s/"$//'); }
login() {
  web login >"$work/page"
  csrf
  web login -o "$work/page" --data-urlencode "authenticity_token=$csrf" -d username=admin --data-urlencode "password=$1" || true
}
# The app signs in over a few redirects.
signed_in() {
  for _ in 1 2 3 4 5; do
    next=$(sed -n 's|^[Ll]ocation: https://app.example.com/||p' "$work/head" | tr -d '\r')
    [ -n "$next" ] || break
    web "$next" -o "$work/page"
  done
  web my/account >"$work/page"
  csrf
  json users/me | jq -e '.login == "admin"' >/dev/null || { echo "cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  password=$(docker exec "$3-openproject-1" printenv OPENPROJECT_SEED__ADMIN__USER__PASSWORD)
  login "$password"
  # The first sign-in asks for a new password.
  csrf
  web account/change_password -o "$work/page" --data-urlencode "authenticity_token=$csrf" -d password_change_user=admin --data-urlencode "password=$password" \
    -d new_password=Kept-by-Deplo-2026 -d new_password_confirmation=Kept-by-Deplo-2026 || true
  signed_in
  project=$(json projects --data '{"name": "Kept project", "identifier": "kept"}' | jq -re .id)
  task=$(json "projects/$project/work_packages" --data '{"subject": "Kept task", "description": {"raw": "Kept text"}}' | jq -re .id)
  json "work_packages/$task/activities" --data '{"comment": {"raw": "Kept comment"}}' >/dev/null
  printf 'Kept file' >"$work/kept.txt"
  api "work_packages/$task/attachments" -F 'metadata={"fileName": "kept.txt"}' -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  login Kept-by-Deplo-2026
  signed_in
  json projects/kept | jq -e '.name == "Kept project"' >/dev/null || { echo "the project is gone" >&2; exit 1; }
  task=$(json projects/kept/work_packages | jq -re '._embedded.elements[] | select(.subject == "Kept task" and .description.raw == "Kept text") | .id') || { echo "the task is gone" >&2; exit 1; }
  json "work_packages/$task/activities" | jq -e 'any(._embedded.elements[]; .comment.raw == "Kept comment")' >/dev/null || { echo "the comment is gone" >&2; exit 1; }
  file=$(json "work_packages/$task/attachments" | jq -re '._embedded.elements[] | select(.fileName == "kept.txt") | .id') || { echo "the attachment is gone" >&2; exit 1; }
  [ "$(api "attachments/$file/content")" = "Kept file" ] || { echo "the attached file is gone" >&2; exit 1; }
  ;;
esac
