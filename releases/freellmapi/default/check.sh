#!/bin/sh
# A provider key and a chat with an image, through the app's own API. The key comes back decrypted.
set -eu
url=$2
email=$(docker exec "$3-freellmapi-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-freellmapi-1" printenv ADMIN_PASSWORD)
image=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/$path" "$@"
}
token=$(api auth/login --data "{\"email\": \"$email\", \"password\": \"$password\"}" | jq -re .token) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  api keys --data '{"platform": "groq", "key": "gsk_kept-secret", "label": "Kept key"}' >/dev/null
  api conversations --data "{\"title\": \"Kept chat\", \"messages\": [
    {\"role\": \"user\", \"content\": \"Kept question\", \"images\": [\"data:image/png;base64,$image\"]}, {\"role\": \"assistant\", \"content\": \"Kept answer\"}
  ]}" >/dev/null
  ;;
verify)
  id=$(api keys | jq -re '.[] | select(.label == "Kept key") | .id') || { echo "the key is gone" >&2; exit 1; }
  [ "$(api "keys/$id/reveal" -X POST -H "x-reauth-password: $password" | jq -r .key)" = gsk_kept-secret ] || { echo "the key cannot be read" >&2; exit 1; }
  id=$(api conversations | jq -re '.[] | select(.title == "Kept chat") | .id') || { echo "the chat is gone" >&2; exit 1; }
  chat=$(api "conversations/$id")
  echo "$chat" | jq -e '.messages[0].content == "Kept question" and .messages[1].content == "Kept answer"' >/dev/null || { echo "the chat lost its text" >&2; exit 1; }
  sha=$(echo "$chat" | jq -r '.messages[0].images[0]' | grep -oE '[0-9a-f]{64}')
  [ "$(api "conversations/attachments/$sha" | base64 -w 0)" = "$image" ] || { echo "its image is gone" >&2; exit 1; }
  ;;
esac
