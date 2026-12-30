#!/bin/sh
# An account with its workspace, its logo and a company, through the app's own API.
set -eu
url=$2
site=https://app.example.com
api() {
  path=$1
  shift
  answer=$(curl -fsS -m 200 -H "Origin: $site" -H "Authorization: Bearer ${token:-}" "$url/$path" "$@")
  echo "$answer" | jq -e 'has("errors") | not' >/dev/null || { echo "$path refused: $answer" | cut -c1-600 >&2; return 1; }
  echo "$answer"
}
ask() { api "$1" -H "Content-Type: application/json" --data "$(jq -n --arg query "$2" '{$query}')"; }
enter() { token=$(ask metadata "mutation { getAuthTokensFromLoginToken(loginToken: \"$1\", origin: \"$site\") { tokens { accessOrWorkspaceAgnosticToken { token } } } }" | jq -re '.data[].tokens.accessOrWorkspaceAgnosticToken.token'); }
user='email: "keeper@example.com", password: "Kept-by-Deplo-2026"'
login() {
  token=
  enter "$(ask metadata "mutation { getLoginTokenFromCredentials($user, origin: \"$site\") { loginToken { token } } }" | jq -re '.data[].loginToken.token')" || { echo "cannot log in" >&2; exit 1; }
}
image=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==
case $1 in
seed)
  token=$(ask metadata "mutation { signUp($user) { tokens { accessOrWorkspaceAgnosticToken { token } } } }" | jq -re '.data[].tokens.accessOrWorkspaceAgnosticToken.token')
  key=$(ask metadata 'mutation { signUpInNewWorkspace(input: {displayName: "Kept workspace"}) { loginToken { token } } }' | jq -re '.data[].loginToken.token')
  token=
  enter "$key"
  ask metadata 'mutation { activateWorkspace(data: {}) { id } }' >/dev/null
  # Only who signs in now is a member of the new workspace.
  login
  ask graphql 'mutation { createCompany(data: {name: "Kept company"}) { id } }' >/dev/null
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  echo "$image" | base64 -d >"$file"
  api metadata -F 'operations={"query": "mutation ($file: Upload!) { uploadWorkspaceLogo(file: $file) { id } }", "variables": {"file": null}}' \
    -F 'map={"0": ["variables.file"]}' -F "0=@$file;type=image/png;filename=kept.png" >/dev/null
  ;;
verify)
  # The app starts even when its own migration fails, and only writes it in its log.
  ! docker logs "$3-twenty-server-1" 2>&1 | grep "Upgrade completed with errors" >&2 || exit 1
  login
  ask graphql '{ companies(filter: {name: {eq: "Kept company"}}) { edges { node { name } } } }' | jq -e '.data.companies.edges | length == 1' >/dev/null || { echo "the company is gone" >&2; exit 1; }
  workspace=$(ask metadata '{ currentUser { currentWorkspace { displayName logo } } }' | jq -ce .data.currentUser.currentWorkspace)
  [ "$(echo "$workspace" | jq -r .displayName)" = "Kept workspace" ] || { echo "the workspace lost its name" >&2; exit 1; }
  logo=$(echo "$workspace" | jq -r .logo)
  [ "$(curl -fsS -m 30 "$url/${logo#"$site"/}" | head -c 8 | od -An -tx1 | tr -d ' ')" = 89504e470d0a1a0a ] || { echo "the logo is gone" >&2; exit 1; }
  ;;
esac
