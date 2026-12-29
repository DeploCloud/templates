#!/bin/sh
# A community with a post, its picture and a comment, through the app's own API.
set -eu
url=$2
picture=$(mktemp)
trap 'rm -f "$picture"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$picture"
api() {
  path=$1
  shift
  curl --fail-with-body -sS -m 60 -H "Host: app.example.com" -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v3/$path" "$@"
}
login() {
  # The proxy answers before the server behind it does.
  for _ in $(seq 60); do
    token=$(api user/login --data "{\"username_or_email\": \"admin\", \"password\": \"$(docker exec "$3-lemmy-1" printenv LEMMY_ADMIN_PASSWORD)\"}" 2>/dev/null | jq -re .jwt) && return
    sleep 2
  done
  echo "cannot log in" >&2
  exit 1
}
login "$@"
case $1 in
seed)
  file=$(curl --fail-with-body -sS -m 60 -H "Host: app.example.com" -H "Authorization: Bearer $token" -F "images[]=@$picture;type=image/png;filename=kept.png" "$url/pictrs/image" | jq -re '.files[0].file')
  community=$(api community --data '{"name": "kept", "title": "Kept community"}' | jq -re .community_view.community.id)
  post=$(api post --data "{\"name\": \"Kept post\", \"community_id\": $community, \"body\": \"Kept text ![](https://app.example.com/pictrs/image/$file)\"}" | jq -re .post_view.post.id)
  api comment --data "{\"content\": \"Kept comment\", \"post_id\": $post}" >/dev/null
  ;;
verify)
  post=$(api "post/list?community_name=kept" | jq -ce '.posts[] | select(.post.name == "Kept post" and .creator.name == "admin") | .post') || { echo "the post is gone" >&2; exit 1; }
  api "comment/list?post_id=$(echo "$post" | jq .id)" | jq -e 'any(.comments[]; .comment.content == "Kept comment")' >/dev/null || { echo "the comment is gone" >&2; exit 1; }
  file=$(echo "$post" | jq -r .body | grep -o '/pictrs/image/[^)]*') || { echo "the post lost its text: $post" >&2; exit 1; }
  curl -fsS -m 30 -H "Host: app.example.com" "$url$file" -o "$picture.now" && [ "$(head -c 200 "$picture.now" | od -An -tx1 -N 8 | tr -d ' \n')" = 89504e470d0a1a0a ] || { rm -f "$picture.now"; echo "its picture is gone" >&2; exit 1; }
  rm -f "$picture.now"
  ;;
esac
