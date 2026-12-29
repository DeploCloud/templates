#!/bin/sh
# A question with a picture, and its answer, through the app's own API.
set -eu
url=$2
email=$(docker exec "$3-apache-answer-1" printenv ADMIN_EMAIL)
password=$(docker exec "$3-apache-answer-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 30 -H "Authorization: ${token:-}" "$url/answer/api/v1/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
token=$(json user/login/email --data "$(jq -n --arg email "$email" --arg password "$password" '{e_mail: $email, pass: $password}')" | jq -re .data.access_token) ||
  { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  picture=$(echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d |
    api file -F source=post -F "file=@-;filename=kept.png;type=image/png" | jq -re .data)
  question=$(json question --data "{\"title\": \"Kept question\", \"content\": \"Kept text of the question ![kept]($picture)\", \"tags\": [{\"slug_name\": \"kept\", \"display_name\": \"kept\", \"original_text\": \"\"}]}" | jq -re .data.id)
  json answer --data "{\"question_id\": \"$question\", \"content\": \"Kept text of the answer\"}" >/dev/null
  ;;
verify)
  question=$(api "question/page?page=1&page_size=20&order=newest" | jq -re '.data.list[] | select(.title == "Kept question") | .id') || { echo "the question is gone" >&2; exit 1; }
  text=$(api "question/info?id=$question" | jq -re .data.content)
  case $text in *"Kept text of the question"*) ;; *) echo "the question lost its text: $text" >&2; exit 1 ;; esac
  api "answer/page?question_id=$question&page=1&page_size=20&order=default" | jq -e 'any(.data.list[]; .content | contains("Kept text of the answer"))' >/dev/null || { echo "its answer is gone" >&2; exit 1; }
  picture=$(echo "$text" | grep -o 'uploads/[^)]*') || { echo "the question lost its picture: $text" >&2; exit 1; }
  type=$(curl -fsS -m 30 -o /dev/null -w '%{content_type}' "$url/$picture")
  [ "$type" = image/png ] || { echo "the picture's file is gone: $type" >&2; exit 1; }
  ;;
esac
