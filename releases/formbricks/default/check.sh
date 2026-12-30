#!/bin/sh
# The first account with its organization, a survey and an answer to it, through the app's own pages and API.
# And the token of an integration, which only a real account of Slack gives: it is written in the database.
set -eu
url=$2
app=$3-formbricks-1
cube=$3-formbricks-cube-1
db=$3-formbricks-db-1
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
web() {
  path=$1
  shift
  # Version 6.3 refuses what a signed-in person sends without the last header, which every browser adds.
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "X-Forwarded-Proto: https" -H "Sec-Fetch-Site: same-origin" "$url/$path" "$@"
}
# form <page> <action> <fields> <path> <fields>: sends a form of a page. One of the page's scripts has what it calls:
# an action with an id in version 6.2, a path of the API from version 6.3.
form() {
  for script in $(web "$1" | grep -oE '/_next/static/[^"\\ ]+\.js' | sort -u); do
    text=$(web "${script#/}")
    action=$(printf '%s\n' "$text" | grep -oE "[0-9a-f]{40,42}\"[^()]{0,120}\"$2\"" | head -n 1 | cut -d '"' -f 1)
    if [ -n "$action" ]; then
      answer=$(web "$1" -H "Next-Action: $action" -H "Accept: text/x-component" -H "Content-Type: text/plain;charset=UTF-8" --data "[$3]")
      case $answer in *serverError* | *validationErrors*) echo "$2: $answer" >&2; exit 1 ;; esac
      return
    fi
    if printf '%s\n' "$text" | grep -qE "[\"'\`]/$4[\"'\`]"; then
      web "$4" -H "Content-Type: application/json" --data "$5" >/dev/null || { echo "$4 refuses the form of $1" >&2; exit 1; }
      return
    fi
  done
  echo "the page $1 has no $2 and no $4" >&2
  exit 1
}
# Seconds after a change the app writes its permissions again, delete first: a read in between is refused.
read_again() { web "$1" --retry 5 --retry-delay 2 --retry-all-errors; }
login() { web api/auth/sign-in/email -H "Origin: https://app.example.com" -H "Content-Type: application/json" --data '{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null; }
for _ in $(seq 60); do
  web health >/dev/null 2>&1 && ready=1 && break
  sleep 2
done
[ -n "${ready:-}" ] || { echo "the app does not answer" >&2; exit 1; }
if [ "$1" = seed ]; then
  keeper='{"name": "Keeper", "email": "keeper@example.com", "password": "Kept-by-Deplo-2026", "userLocale": "en-US"}'
  form setup/signup createUserAction "$keeper" api/internal/signups "$keeper"
  login
  form setup/organization/create createOrganizationAction '{"organizationName": "Kept organization"}' api/internal/organizations '{"name": "Kept organization"}'
else
  login || { echo "cannot log in" >&2; exit 1; }
fi
workspace=$(web "" -L | grep -oE 'orkspaceIds?\\*":\[?\\*"[a-z0-9]{20,}' | head -n 1 | grep -oE '[a-z0-9]{20,}$') || true
[ -n "$workspace" ] || { echo "the workspace is gone" >&2; exit 1; }
case $1 in
seed)
  survey=$(web api/v3/surveys -H "Content-Type: application/json" --data "{\"workspaceId\": \"$workspace\", \"name\": \"Kept survey\", \"type\": \"link\", \"status\": \"inProgress\", \"defaultLanguage\": \"en-US\",
    \"blocks\": [{\"id\": \"clbk1234567890123456789012\", \"name\": \"Kept block\", \"elements\": [{\"id\": \"kept\", \"type\": \"openText\", \"headline\": {\"en-US\": \"Kept question\"}, \"required\": true}]}]}" | jq -re .data.id)
  docker exec "$db" psql -U postgres -d formbricks -qc "INSERT INTO \"Integration\" (id, type, \"workspaceId\", config) VALUES ('kept', 'slack', '$workspace', '{\"key\": {\"app_id\": \"kept\", \"authed_user\": {\"id\": \"kept\"}, \"token_type\": \"bot\", \"access_token\": \"kept-token\", \"bot_user_id\": \"kept\", \"team\": {\"id\": \"kept\", \"name\": \"kept\"}}, \"data\": []}')"
  curl -fsS -m 60 "$url/api/v2/client/$workspace/responses" -H "Content-Type: application/json" --data "{\"surveyId\": \"$survey\", \"finished\": true, \"data\": {\"kept\": \"Kept answer\"}}" >/dev/null
  ;;
verify)
  survey=$(read_again "api/v3/surveys?workspaceId=$workspace" | jq -re '.data[] | select(.name == "Kept survey") | .id') || { echo "the survey is gone" >&2; exit 1; }
  read_again "api/v3/surveys/$survey" | grep -q "Kept question" || { echo "the survey lost its question" >&2; exit 1; }
  read_again "api/v3/responses?workspaceId=$workspace&surveyId=$survey" | grep -q "Kept answer" || { echo "the answer is gone" >&2; exit 1; }
  # Version 6.3 encrypts the token with the app's key.
  token=$(docker exec "$db" psql -U postgres -d formbricks -Atc "SELECT config->'key'->>'access_token' FROM \"Integration\" WHERE id = 'kept'")
  token=$(docker exec -e TOKEN="$token" "$app" node -e '
    const [iv, text, tag] = process.env.TOKEN.split(":"), key = process.env.ENCRYPTION_KEY;
    const open = () => {
      const cipher = require("crypto").createDecipheriv("aes-256-gcm", Buffer.from(key, key.length === 32 ? "latin1" : "hex"), Buffer.from(iv, "hex")).setAuthTag(Buffer.from(tag, "hex"));
      return cipher.update(text, "hex", "utf8") + cipher.final("utf8");
    };
    console.log(tag ? open() : iv);') || true
  [ "$token" = kept-token ] || { echo "the token of the integration is gone" >&2; exit 1; }
  # The numbers of the dashboards come from another service: a question to it, signed the way the app does.
  docker exec "$cube" node -e '
    const now = Math.floor(Date.now() / 1000), text = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
    const kept = Object.fromEntries(["tenantId", "feedbackDirectoryId", "workspaceId", "organizationId", "userId", "jti", "source"].map((claim) => [claim, "kept"]));
    const { CUBEJS_API_SECRET: secret, CUBEJS_JWT_ISSUER: iss, CUBEJS_JWT_AUDIENCE: aud } = process.env;
    const body = `${text({ alg: "HS256", typ: "JWT" })}.${text({ ...kept, scope: "xm:cube:query", iss, aud, iat: now, exp: now + 300 })}`;
    const headers = { Authorization: `${body}.${require("crypto").createHmac("sha256", secret).update(body).digest("base64url")}` };
    const query = encodeURIComponent(JSON.stringify({ measures: ["FeedbackRecords.count"] }));
    (async () => {
      let answer;
      for (let left = 20; left && !answer?.data; left--) {
        answer = await (await fetch(`http://127.0.0.1:4000/cubejs-api/v1/load?query=${query}`, { headers })).json();
        if (answer.error && answer.error !== "Continue wait") break;
      }
      if (!answer.data) throw new Error(answer.error);
    })().catch((error) => { console.error(error.message); process.exit(1); });' >&2 || { echo "the dashboards have no numbers" >&2; exit 1; }
  ;;
esac
