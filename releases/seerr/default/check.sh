#!/bin/sh
# The owner, a friend's account, a blocked title and the key of a connected server, through the app's own API.
# The first sign-in needs a media server: here a small one in the app's container answers like Jellyfin.
set -eu
url=$2
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
api() {
  path=$1
  shift
  curl -fsS -m 60 -b "$jar" -c "$jar" -H "Content-Type: application/json" "$url/api/v1/$path" "$@"
}
login() { api auth/local --data "{\"email\": \"$1\", \"password\": \"Kept-by-Deplo-2026\"}" >/dev/null || { echo "$1 cannot log in" >&2; exit 1; }; }
jellyfin='
const user = { Name: "keeper", ServerId: "kept", Id: "0123456789abcdef0123456789abcdef", Configuration: { GroupedFolders: [] }, Policy: { IsAdministrator: true } };
const answers = {
  "/Users/AuthenticateByName": { User: user, AccessToken: "kept" },
  "/Auth/Keys": { Items: [{ AppName: "Seerr", AccessToken: "kept" }] },
  "/System/Info/Public": { ServerName: "Kept server" },
};
require("http").createServer((request, response) => {
  const answer = answers[request.url.split("?")[0]];
  request.resume().on("end", () => {
    response.writeHead(answer ? 200 : 404, { "Content-Type": "application/json" });
    response.end(JSON.stringify(answer ?? {}));
  });
}).listen(8096);
setTimeout(process.exit, 60000);'
case $1 in
seed)
  docker exec -d "$3-seerr-1" node -e "$jellyfin"
  sleep 2
  api auth/jellyfin --data '{"username": "keeper", "password": "kept", "hostname": "127.0.0.1", "port": 8096, "useSsl": false, "urlBase": "", "email": "keeper@example.com", "serverType": 2}' >/dev/null
  api settings/initialize -X POST >/dev/null
  api user/1/settings/password --data '{"newPassword": "Kept-by-Deplo-2026"}'
  api user --data '{"username": "Kept friend", "email": "friend@example.com", "password": "Kept-by-Deplo-2026"}' >/dev/null
  api blocklist --data '{"tmdbId": 603, "mediaType": "movie", "title": "Kept title", "user": 1}'
  api settings/radarr --data '{
    "name": "Kept Radarr", "hostname": "radarr.example.com", "port": 7878, "apiKey": "kept-secret", "useSsl": false, "activeProfileId": 1,
    "activeProfileName": "Any", "activeDirectory": "/movies", "is4k": false, "minimumAvailability": "released", "tags": [], "isDefault": false,
    "syncEnabled": false, "preventSearch": true, "tagRequests": false
  }' >/dev/null
  ;;
verify)
  login friend@example.com
  login keeper@example.com
  api blocklist | jq -e 'any(.results[]; .tmdbId == 603 and .title == "Kept title")' >/dev/null || { echo "the blocked title is gone" >&2; exit 1; }
  api settings/radarr | jq -e 'any(.[]; .name == "Kept Radarr" and .apiKey == "kept-secret")' >/dev/null || { echo "the connected server is gone" >&2; exit 1; }
  api settings/public | jq -e .initialized >/dev/null || { echo "it asks for the first setup again" >&2; exit 1; }
  ;;
esac
