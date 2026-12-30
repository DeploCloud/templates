#!/bin/sh
# A bucket with a file and the access key of another app, made in the web console; that key then reads the file back.
set -eu
url=$2
user=$(docker exec "$3-silo-1" printenv MINIO_ROOT_USER)
password=$(docker exec "$3-silo-1" printenv MINIO_ROOT_PASSWORD)
s3() {
  key=$1
  path=$2
  shift 2
  curl -fsS -m 60 --aws-sigv4 "aws:amz:us-east-1:s3" -u "$key" "$url/$path" "$@"
}
case $1 in
seed)
  # The console answers on a port of its own.
  console=http://$(docker inspect "$3-silo-1" --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'):9001/api/v1
  cookie=$(jq -n --arg user "$user" --arg password "$password" '{accessKey: $user, secretKey: $password}' |
    curl -fsS -m 30 -o /dev/null -D - -H "Content-Type: application/json" --data @- "$console/login" | sed -n 's/^[Ss]et-[Cc]ookie: \(token=[^;]*\).*/\1/p')
  curl -fsS -m 30 -o /dev/null -H "Cookie: $cookie" -H "Content-Type: application/json" "$console/service-account-credentials" \
    --data '{"accessKey": "keeperkeeperkeeper", "secretKey": "Kept-by-Deplo-2026-keeper", "name": "kept"}'
  s3 "$user:$password" kept -X PUT
  s3 "$user:$password" kept/kept.txt -X PUT -H "Content-Type: text/plain" --data "Kept file"
  ;;
verify)
  [ "$(s3 keeperkeeperkeeper:Kept-by-Deplo-2026-keeper kept/kept.txt)" = "Kept file" ] || { echo "the file or its access key is gone" >&2; exit 1; }
  ;;
esac
