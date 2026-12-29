#!/bin/sh
# A category and a topic in it with an uploaded image, posted by the first administrator from the app's own page.
set -eu
url=$2
email=$(docker exec "$3-discourse-app-1" printenv DISCOURSE_DEVELOPER_EMAILS)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
web() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" -H "X-Forwarded-Proto: https" -H "X-Requested-With: XMLHttpRequest" -H "X-CSRF-Token: ${csrf:-}" "$url/$path" "$@"
}
touch "$work/jar"
password=$(docker inspect "$3-discourse-app-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ADMIN_PASSWORD=//p')
csrf=$(web session/csrf.json | jq -re .csrf)
web session.json --data-urlencode "login=$email" --data-urlencode "password=$password" | jq -e '.user.id' >/dev/null || { echo "cannot log in" >&2; exit 1; }
csrf=$(web session/csrf.json | jq -re .csrf)
case $1 in
seed)
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
  image=$(web uploads.json -F upload_type=composer -F "file=@$work/kept.png;type=image/png" | jq -re .short_url)
  category=$(web categories.json -d "name=Kept category" -d color=0088CC -d text_color=FFFFFF | jq -re .category.id)
  web posts.json -d "category=$category" --data-urlencode "title=Kept topic, written before the update" --data-urlencode "raw=Kept text of the first post in this topic.

![kept]($image)" >/dev/null
  ;;
verify)
  web categories.json | jq -e '.category_list.categories[] | select(.name == "Kept category")' >/dev/null || { echo "the category is gone" >&2; exit 1; }
  id=$(web latest.json | jq -re '.topic_list.topics[] | select(.title == "Kept topic, written before the update") | .id') || { echo "the topic is gone" >&2; exit 1; }
  post=$(web "t/$id.json" | jq -re '.post_stream.posts[0].cooked')
  echo "$post" | grep -q "Kept text of the first post" || { echo "its text is gone" >&2; exit 1; }
  image=$(echo "$post" | grep -o '/uploads/[^" ]*\.png' | head -n 1)
  web "${image#/}" | head -c 8 | cmp -s - "$(printf '\211PNG\r\n\032\n' >"$work/png"; echo "$work/png")" || { echo "its image is gone: $post" >&2; exit 1; }
  ;;
esac
