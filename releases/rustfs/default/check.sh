#!/bin/sh
# A bucket with a file, and the access key of another app, which reads it back.
set -eu
url=$2
user=$(docker exec "$3-rustfs-1" printenv RUSTFS_ACCESS_KEY)
password=$(docker exec "$3-rustfs-1" printenv RUSTFS_SECRET_KEY)
s3() {
  key=$1
  path=$2
  shift 2
  curl -fsS -m 60 --aws-sigv4 "aws:amz:us-east-1:s3" -u "$key" "$url/$path" "$@"
}
case $1 in
seed)
  s3 "$user:$password" rustfs/admin/v3/add-service-accounts -X PUT -H "Content-Type: application/json" \
    --data '{"accessKey": "keeperkeeperkeeper", "secretKey": "Kept-by-Deplo-2026-keeper", "name": "kept", "description": "Kept key"}' >/dev/null
  s3 "$user:$password" kept -X PUT
  s3 "$user:$password" kept/kept.txt -X PUT -H "Content-Type: text/plain" --data "Kept file"
  # A key tried before it existed stays refused for up to a minute.
  for _ in $(seq 45); do
    s3 keeperkeeperkeeper:Kept-by-Deplo-2026-keeper kept/kept.txt >/dev/null 2>&1 && break
    sleep 2
  done
  ;;
verify)
  [ "$(s3 keeperkeeperkeeper:Kept-by-Deplo-2026-keeper kept/kept.txt)" = "Kept file" ] || { echo "the file or its access key is gone" >&2; exit 1; }
  ;;
esac
