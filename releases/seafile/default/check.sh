#!/bin/sh
# An account with a file in a library, a share link to it and an encrypted library, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Authorization: Token ${token:-}" "$url/$path" "$@"
}
login() {
  # The page answers before the file server behind it does.
  for _ in $(seq 60); do
    token=$(api api2/auth-token/ --data-urlencode "username=$1" --data-urlencode "password=$2" 2>/dev/null | jq -re .token) && return
    sleep 2
  done
  echo "cannot log in as $1" >&2
  exit 1
}
# The app gives its links with its domain.
link() { api "$@" | jq -r . | sed 's|^https*://[^/]*/||'; }
case $1 in
seed)
  login "$(docker exec "$3-seafile-1" printenv INIT_SEAFILE_ADMIN_EMAIL)" "$(docker exec "$3-seafile-1" printenv INIT_SEAFILE_ADMIN_PASSWORD)"
  api api/v2.1/admin/users/ -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d name=Keeper >/dev/null
  login keeper@example.com Kept-by-Deplo-2026
  printf 'Kept file' >"$work/kept.txt"
  library=$(api api2/repos/ -d "name=Kept library" | jq -re .repo_id)
  api "$(link "api2/repos/$library/upload-link/")" -F parent_dir=/ -F "file=@$work/kept.txt" >/dev/null
  api api/v2.1/share-links/ -d "repo_id=$library" -d path=/kept.txt >/dev/null
  secret=$(api api2/repos/ -d "name=Kept secret" -d passwd=Kept-by-Deplo-2026 | jq -re .repo_id)
  printf 'Kept secret' >"$work/secret.txt"
  api "api2/repos/$secret/" -d password=Kept-by-Deplo-2026 >/dev/null
  api "$(link "api2/repos/$secret/upload-link/")" -F parent_dir=/ -F "file=@$work/secret.txt" >/dev/null
  ;;
verify)
  login keeper@example.com Kept-by-Deplo-2026
  libraries=$(api api2/repos/)
  library=$(echo "$libraries" | jq -re '.[] | select(.name == "Kept library") | .id') || { echo "the library is gone" >&2; exit 1; }
  [ "$(api "$(link "api2/repos/$library/file/?p=/kept.txt")")" = "Kept file" ] || { echo "the file is gone" >&2; exit 1; }
  shared=$(api "api/v2.1/share-links/?repo_id=$library" | jq -re '.[0].link' | sed 's|^https*://[^/]*/||') || { echo "the share link is gone" >&2; exit 1; }
  file=$(curl -sS -m 30 -o /dev/null -w '%{redirect_url}' -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$shared?dl=1" | sed 's|^https*://[^/]*/||')
  [ "$(curl -fsS -m 30 -H "Host: app.example.com" "$url/$file")" = "Kept file" ] || { echo "the share link does not open" >&2; exit 1; }
  secret=$(echo "$libraries" | jq -re '.[] | select(.name == "Kept secret" and .encrypted) | .id') || { echo "the encrypted library is gone" >&2; exit 1; }
  api "api2/repos/$secret/" -d password=Kept-by-Deplo-2026 >/dev/null || { echo "the encrypted library does not open" >&2; exit 1; }
  [ "$(api "$(link "api2/repos/$secret/file/?p=/secret.txt")")" = "Kept secret" ] || { echo "the encrypted file is gone" >&2; exit 1; }
  ;;
esac
