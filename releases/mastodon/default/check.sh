#!/bin/sh
# A post with an image, sent by the owner's account signed in as an app would be.
set -eu
url=$2
email=$(docker exec "$3-mastodon-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-mastodon-1" printenv ADMIN_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
: >"$work/jar"
# It answers only to its own name, and its cookies only travel over https: curl's own jar would keep them back.
web() {
  path=$1
  shift
  curl -fsS -m 60 -D "$work/head" -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "X-Forwarded-For: 192.0.2.1" \
    -H "Cookie: $(paste -s -d ';' "$work/jar")" -H "Authorization: ${token:+Bearer $token}" "$url/$path" "$@"
  { sed -n 's/^set-cookie: \([^;]*\).*/\1/Ip' "$work/head"; cat "$work/jar"; } | awk -F= '!seen[$1]++' >"$work/new"
  mv "$work/new" "$work/jar"
}
csrf() { web "$1" | grep -o 'name="authenticity_token" value="[^"]*"' | head -n 1 | cut -d '"' -f 4; }
login() {
  back=https://kept.example.com/
  app=$(web api/v1/apps -d client_name=Kept -d redirect_uris=$back -d "scopes=read write")
  id=$(echo "$app" | jq -re .client_id)
  key=$(csrf auth/sign_in)
  web auth/sign_in -o /dev/null --data-urlencode "authenticity_token=$key" --data-urlencode "user[email]=$email" --data-urlencode "user[password]=$password"
  ask="client_id=$id&redirect_uri=$back&response_type=code&scope=read+write"
  key=$(csrf "oauth/authorize?$ask")
  code=$(web oauth/authorize -o /dev/null -w '%{redirect_url}' --data-urlencode "authenticity_token=$key" -d "$ask" | sed -n 's/.*[?&]code=\([^&]*\).*/\1/p')
  token=$(web oauth/token -d grant_type=authorization_code -d "code=$code" -d "client_id=$id" -d "client_secret=$(echo "$app" | jq -re .client_secret)" -d redirect_uri=$back |
    jq -re .access_token) || { echo "cannot log in" >&2; exit 1; }
}
login
case $1 in
seed)
  echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
  media=$(web api/v2/media -F "file=@$work/kept.png;type=image/png" -F "description=Kept image" | jq -re .id)
  web api/v1/statuses -d "status=Kept post" -d visibility=private -d "media_ids[]=$media" >/dev/null
  ;;
verify)
  me=$(web api/v1/accounts/verify_credentials | jq -re .id)
  post=$(web "api/v1/accounts/$me/statuses" | jq -ce '.[] | select((.content | contains("Kept post")) and .visibility == "private")') || { echo "the post is gone" >&2; exit 1; }
  image=$(echo "$post" | jq -re '.media_attachments[] | select(.description == "Kept image") | .url') || { echo "its image is not listed" >&2; exit 1; }
  web "${image#https://app.example.com/}" | head -c 8 | cmp -s - "$(printf '\211PNG\r\n\032\n' >"$work/png"; echo "$work/png")" || { echo "its image is gone" >&2; exit 1; }
  ;;
esac
