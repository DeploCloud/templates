#!/bin/sh
# The first setup, a private link with a tag and a note that holds the user's API key, and a backup.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -sS --fail-with-body -m 90 -b "$work/jar" -c "$work/jar" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" "$url/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
api() {
  path=$1
  shift
  curl -sS --fail-with-body -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Accept: application/json" -H "Authorization: Bearer $token" "$url/api/v2/$path" "$@" || { echo "$path failed" >&2; return 1; }
}
form() {
  page=$1
  target=$2
  shift 2
  csrf=$(web "$page" | grep -o 'name="_token"[^>]*value="[^"]*"' | sed 's/.*value="//; s/"//' | head -n 1)
  web "$target" -o /dev/null -w '%{redirect_url}' --data-urlencode "_token=$csrf" "$@"
}
login() {
  form login login -d email=keeper@example.com -d password=Kept-by-Deplo-2026 >/dev/null
  [ "$(web dashboard -o /dev/null -w '%{http_code}')" = 200 ] || { echo "cannot log in" >&2; exit 1; }
}
touch "$work/jar"
case $1 in
seed)
  password=$(docker exec "$3-linkace-1" printenv DB_PASSWORD)
  next=$(form setup/database setup/database -d connection=mysql -d db_host=linkace-db -d db_port=3306 -d db_name=linkace -d db_user=linkace --data-urlencode "db_password=$password")
  case $next in */setup/account) ;; *) echo "the database is refused: $next" >&2; exit 1 ;; esac
  form setup/account setup/account -d name=keeper -d email=keeper@example.com -d password=Kept-by-Deplo-2026 -d password_confirmation=Kept-by-Deplo-2026 >/dev/null
  web setup/complete -o /dev/null
  form settings/api-tokens settings/api-tokens -d token_name=kept >/dev/null
  token=$(web settings/api-tokens | grep -oE '[0-9]+\|[A-Za-z0-9]{40,}' | head -n 1)
  link=$(api links -H "Content-Type: application/json" --data '{"url": "https://kept.example.com/", "title": "Kept link", "description": "Kept text", "tags": ["kept"], "lists": [], "visibility": 3, "check_disabled": true}' | jq -re .id)
  api notes -H "Content-Type: application/json" --data "{\"link_id\": $link, \"note\": \"$token\", \"visibility\": 3}" >/dev/null
  docker exec "$3-linkace-cron-1" php artisan backup:run --disable-notifications >"$work/backup" || { cat "$work/backup" >&2; exit 1; }
  ;;
verify)
  login
  form settings/api-tokens settings/api-tokens -d "token_name=kept-$(date +%s)" >/dev/null
  token=$(web settings/api-tokens | grep -oE '[0-9]+\|[A-Za-z0-9]{40,}' | head -n 1)
  link=$(api links | jq -re '.data[] | select(.title == "Kept link" and .description == "Kept text" and .visibility == 3) | .id') || { echo "the link is gone" >&2; exit 1; }
  token=$(api "links/$link/notes" | jq -re '.data[0].note') || { echo "its note is gone" >&2; exit 1; }
  api "links/$link" | jq -e 'any(.tags[]; .name == "kept")' >/dev/null || { echo "the key made before works no more, or the tag is gone" >&2; exit 1; }
  api "search/links?query=Kept&search_title=1" | jq -e 'any(.data[]; .title == "Kept link")' >/dev/null || { echo "the search does not find the link" >&2; exit 1; }
  docker exec "$3-linkace-1" find /app/storage/app/backups -name '*.zip' -size +0 | grep -q . || { echo "the backup is gone" >&2; exit 1; }
  ;;
esac
