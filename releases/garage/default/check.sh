#!/bin/sh
# A bucket with a file of 100 KB and the access key that may read it, made in the web interface. The file holds the key, to
# read it again with that key through the S3 address.
set -eu
url=$2
password=$(docker inspect "$3-garage-setup-1" --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^ADMIN_PASSWORD=//p')
s3=http://$(docker inspect "$3-garage-node-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):3900
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$work/jar" -c "$work/jar" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
json auth/login --data "{\"username\": \"admin\", \"password\": \"$password\"}" >/dev/null || { echo "cannot log in" >&2; exit 1; }
case $1 in
seed)
  bucket=$(json v2/CreateBucket --data '{"globalAlias": "kept"}' | jq -re .id)
  json v2/CreateKey --data '{"name": "Kept key"}' >"$work/key"
  key=$(jq -re .accessKeyId "$work/key")
  json v2/AllowBucketKey --data "{\"bucketId\": \"$bucket\", \"accessKeyId\": \"$key\", \"permissions\": {\"read\": true, \"write\": true, \"owner\": true}}" >/dev/null
  { echo "$key:$(jq -re .secretAccessKey "$work/key")"; seq 20000; } >"$work/kept.txt"
  api browse/kept/kept.txt -X PUT -F "file=@$work/kept.txt;type=text/plain" >/dev/null
  ;;
verify)
  api "browse/kept/kept.txt?view=1" -o "$work/kept.txt" || { echo "the file is gone" >&2; exit 1; }
  key=$(head -n 1 "$work/kept.txt")
  curl -fsS -m 60 --aws-sigv4 aws:amz:garage:s3 -u "$key" -H "x-amz-content-sha256: UNSIGNED-PAYLOAD" "$s3/kept/kept.txt" -o "$work/again.txt" || { echo "the access key is gone" >&2; exit 1; }
  { echo "$key"; seq 20000; } | cmp -s - "$work/again.txt" || { echo "the file is damaged" >&2; exit 1; }
  ;;
esac
