#!/bin/sh
# Nothing to seed: chats and connections live in the browser and the app has no volume. The gate, the page and the API that runs queries answer.
set -eu
[ "$1" != inputs ] || { echo "OPENAI_API_KEY=kept-dummy-key"; exit; }
[ "$1" = verify ] || exit 0
url=$2
password=$(docker exec "$3-sqlchat-auth-1" printenv ADMIN_PASSWORD)
web() {
  path=$1
  shift
  curl -sS -m 30 -u "admin:$password" "$url/$path" "$@"
}
[ "$(curl -sS -m 30 -o /dev/null -w '%{http_code}' "$url/")" = 401 ] || { echo "it opens without the password" >&2; exit 1; }
web "" | grep -q "SQL Chat" || { echo "the page is gone: $(web "" | head -c 600)" >&2; exit 1; }
# No database listens there: the answer comes from the driver.
answer=$(web api/connection/test -H "Content-Type: application/json" --data '{"connection": {"id": "kept", "title": "Kept", "engineType": "POSTGRESQL", "host": "127.0.0.1", "port": "1", "username": "kept", "password": "kept"}}')
echo "$answer" | jq -e '.code == "ECONNREFUSED"' >/dev/null || { echo "its API does not reach databases: $answer" >&2; exit 1; }
