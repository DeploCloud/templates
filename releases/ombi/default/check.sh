#!/bin/sh
# The first setup, a friend's account, the movie the friend asks for, an issue and the key of a connected server, through
# the app's own API. The movie's details come from The Movie Database.
set -eu
url=$2
answer=$(mktemp)
trap 'rm -f "$answer"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() {
  token=$(api Token --data "{\"username\": \"$1\", \"password\": \"Kept-by-Deplo-2026\", \"rememberMe\": false, \"usePlexOAuth\": false}" | jq -re .access_token) || { echo "$1 cannot log in" >&2; exit 1; }
}
case $1 in
seed)
  api Identity/Wizard --data '{"username": "keeper", "password": "Kept-by-Deplo-2026", "usePlexAdminAccount": false}' >"$answer"
  jq -e .result "$answer" >/dev/null || { echo "the setup fails: $(cat "$answer")" >&2; exit 1; }
  login keeper
  api Identity --data '{"userName": "friend", "alias": "Kept friend", "emailAddress": "friend@example.com", "password": "Kept-by-Deplo-2026", "userType": 1,
    "claims": [{"value": "RequestMovie", "enabled": true}]}' >"$answer"
  jq -e .successful "$answer" >/dev/null || { echo "the account is not made: $(cat "$answer")" >&2; exit 1; }
  api Settings/sonarr --data '{"enabled": false, "apiKey": "kept-secret", "ip": "sonarr.example.com", "port": 8989, "qualityProfile": "1", "rootPath": "1"}' >/dev/null
  api Issues/categories --data '{"value": "Kept category"}' >/dev/null
  category=$(api Issues/categories | jq -re '.[0].id')
  login friend
  api Request/movie --data '{"theMovieDbId": 10378, "languageCode": "en"}' >"$answer"
  jq -e .result "$answer" >/dev/null || { echo "the movie is not requested: $(cat "$answer")" >&2; exit 1; }
  api Issues --data "{\"title\": \"Big Buck Bunny\", \"requestType\": 1, \"providerId\": \"10378\", \"subject\": \"Kept issue\", \"description\": \"Kept text\", \"issueCategoryId\": $category}" >/dev/null
  ;;
verify)
  login friend
  login keeper
  api Request/movie | jq -e 'any(.[]; .theMovieDbId == 10378 and .title == "Big Buck Bunny" and .requestedUser.userName == "friend")' >/dev/null || { echo "the requested movie is gone: $(api Request/movie)" >&2; exit 1; }
  api Issues | jq -e 'any(.[]; .subject == "Kept issue" and .description == "Kept text")' >/dev/null || { echo "the issue is gone" >&2; exit 1; }
  api Settings/sonarr | jq -e '.apiKey == "kept-secret" and .ip == "sonarr.example.com"' >/dev/null || { echo "the connected server is gone" >&2; exit 1; }
  ;;
esac
