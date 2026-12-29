#!/bin/sh
# A bucket with a small file and one of several blocks, through the app's own S3 API.
set -eu
url=$2
keys=$(docker exec "$3-juicefs-1" printenv MINIO_ROOT_USER):$(docker exec "$3-juicefs-1" printenv MINIO_ROOT_PASSWORD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
s3() {
  path=$1
  shift
  curl -fsS -m 60 --aws-sigv4 "aws:amz:us-east-1:s3" -u "$keys" "$url/$path" "$@"
}
printf 'Kept file' >"$work/kept.txt"
yes "Kept block" | head -c 9000000 >"$work/kept.bin"
case $1 in
seed)
  s3 kept -X PUT
  s3 kept/folder/kept.txt -T "$work/kept.txt" -H "Content-Type: text/plain"
  s3 kept/kept.bin -T "$work/kept.bin"
  ;;
verify)
  s3 "kept?list-type=2" >"$work/list" || { echo "the bucket is gone" >&2; exit 1; }
  grep -q "<Key>folder/kept.txt</Key>" "$work/list" && grep -q "<Key>kept.bin</Key>" "$work/list" || { echo "its files are gone: $(cat "$work/list")" >&2; exit 1; }
  s3 kept/folder/kept.txt | cmp -s - "$work/kept.txt" || { echo "the small file lost its content" >&2; exit 1; }
  s3 kept/kept.bin | cmp -s - "$work/kept.bin" || { echo "the large file lost its content" >&2; exit 1; }
  ;;
esac
