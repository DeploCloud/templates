#!/bin/sh
# An account, a published form with an uploaded picture, and an answer to it, through the app's own API.
set -eu
url=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg== | base64 -d >"$work/kept.png"
web() {
  path=$1
  shift
  curl -fsS -m 30 -D "$work/headers" -H "Cookie: ${session:-}" -H "X-Forwarded-Proto: https" -H "X-Device-Id: kept-device" -H "X-Anonymous-Id: kept-visitor" "$url/$path" "$@"
}
# query <graphql> <input>
query() {
  jq -n --arg query "$1" --argjson input "$2" '{query: $query, variables: {input: $input}}' | web graphql -H "Content-Type: application/json" --data @- >"$work/answer"
  jq -ce 'if .errors then error(.errors | tostring) else .data | to_entries[0].value end' "$work/answer"
}
project() { query 'query { teams { name projects { id name } } }' '{}' | jq -ce '.[].projects[] | select(.name == "Kept project") | .id'; }
# The cookie is for the app's own domain only, curl would not send it here.
signed() { sed -n 's/^set-cookie: \(HEYFORM_SESSION=[^;]*\).*/\1/Ip' "$work/headers"; }
account='{"email": "keeper@example.com", "password": "Kept-by-Deplo-2026"}'
case $1 in
seed)
  query 'mutation ($input: SignUpInput!) { signUp(input: $input) }' "$(echo "$account" | jq -c '. + {name: "Keeper"}')" >/dev/null
  session=$(signed)
  query 'mutation ($input: CreateTeamInput!) { createTeam(input: $input) }' '{"name": "Kept team", "projectName": "Kept project"}' >/dev/null
  project=$(project)
  form=$(query 'mutation ($input: CreateFormInput!) { createForm(input: $input) }' "{\"projectId\": $project, \"name\": \"Kept form\", \"interactiveMode\": 1, \"kind\": 1}")
  picture=$(web api/upload -F "file=@$work/kept.png;type=image/png" | jq -ce .url)
  query 'mutation ($input: UpdateFormSchemasInput!) { publishForm(input: $input) }' "{\"formId\": $form, \"version\": 1, \"drafts\": [
    {\"id\": \"kept_field\", \"kind\": \"short_text\", \"title\": [\"Kept question\"], \"validations\": {\"required\": true}, \"layout\": {\"mediaType\": \"image\", \"mediaUrl\": $picture, \"align\": \"split_right\"}}
  ]}" >/dev/null
  token=$(query 'query ($input: OpenFormInput!) { openForm(input: $input) }' "{\"formId\": $form}")
  query 'mutation ($input: CompleteSubmissionInput!) { completeSubmission(input: $input) { clientSecret } }' "{\"formId\": $form, \"openToken\": $token, \"hiddenFields\": [], \"answers\": {\"kept_field\": \"Kept answer\"}}" >/dev/null
  ;;
verify)
  query 'query ($input: LoginInput!) { login(input: $input) }' "$account" >/dev/null || { echo "cannot log in" >&2; exit 1; }
  session=$(signed)
  project=$(project) || { echo "the project is gone" >&2; exit 1; }
  form=$(query 'query ($input: FormsInput!) { forms(input: $input) { id name } }' "{\"projectId\": $project, \"status\": 1}" | jq -ce '.[] | select(.name == "Kept form") | .id') || { echo "the form is gone" >&2; exit 1; }
  picture=$(query 'query ($input: FormDetailInput!) { formDetail(input: $input) { drafts { id layout } } }' "{\"formId\": $form}" | jq -re '.drafts[] | select(.id == "kept_field") | .layout.mediaUrl') || { echo "its question is gone" >&2; exit 1; }
  web "static/${picture#*/static/}" | cmp -s - "$work/kept.png" || { echo "its picture is gone" >&2; exit 1; }
  query 'query ($input: SubmissionsInput!) { submissions(input: $input) { total submissions { answers } } }' "{\"formId\": $form, \"category\": \"inbox\"}" |
    jq -e 'any(.submissions[].answers[]; .value == "Kept answer")' >/dev/null || { echo "the answer is gone" >&2; exit 1; }
  ;;
esac
