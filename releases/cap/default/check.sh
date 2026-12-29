#!/bin/sh
# An account with a recording, its file and the keys of the user's own storage, through the API the Cap apps use.
set -eu
# Without a sending domain the app writes the sign-in code in its log instead of an email.
[ "$1" != inputs ] || { printf 'RESEND_API_KEY=re_kept\nRESEND_FROM_DOMAIN= \n'; exit; }
url=$2
site=https://app.example.com
# The domain sends /cap-videos to a second service: like the domain, this sends its links there.
storage=http://$(docker inspect "$3-cap-minio-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):9000
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Host: app.example.com" -H "X-Forwarded-Proto: https" -H "Origin: $site" -H "Authorization: Bearer ${token:-}" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
# It answers before its first migrations end.
for _ in $(seq 40); do
  json mobile/session/email/request --data '{"email": "keeper@example.com"}' >/dev/null 2>&1 && break
  sleep 2
done
code=$(docker logs "$3-cap-1" 2>&1 | sed -n 's/^Code: \([0-9]*\).*/\1/p' | tail -n 1)
token=$(json mobile/session/email/verify --data "{\"email\": \"keeper@example.com\", \"code\": \"$code\"}" | jq -re .apiKey) || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  id=$(api "desktop/video/create?recordingMode=desktopMP4&name=Kept%20recording" | jq -re .id)
  link=$(json upload/signed --data "{\"videoId\": \"$id\", \"subpath\": \"result.mp4\", \"method\": \"put\"}" | jq -re .presignedPutData.url)
  curl -fsS -m 60 -X PUT -H "Host: app.example.com" -H "Content-Type: video/mp4" "$storage${link#"$site"}" --data-binary "Kept file"
  json desktop/s3/config --data '{"provider": "aws", "accessKeyId": "keeper", "secretAccessKey": "kept-secret", "endpoint": "https://s3.amazonaws.com", "bucketName": "kept", "region": "us-east-1"}' >/dev/null
  ;;
verify)
  id=$(api mobile/caps | jq -re '.caps[] | select(.title == "Kept recording") | .id') || { echo "the recording is gone" >&2; exit 1; }
  link=$(api "mobile/caps/$id/download" | jq -re .url) || { echo "the recording has no file" >&2; exit 1; }
  [ "$(curl -fsS -m 60 -H "Host: app.example.com" "$storage${link#"$site"}")" = "Kept file" ] || { echo "its file is gone" >&2; exit 1; }
  api desktop/s3/config/get | jq -e '.config | .accessKeyId == "keeper" and .secretAccessKey == "kept-secret"' >/dev/null || { echo "the keys are gone" >&2; exit 1; }
  ;;
esac
