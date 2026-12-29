#!/bin/sh
# A note it finds by its meaning, and a conversation with the model an admin connected with its key, through the app's
# own API. The model is a stand-in in the app's container, which signs in callers by that key.
set -eu
[ "$1" != inputs ] || { echo "OPENAI_API_KEY=sk-kept-by-deplo"; exit; }
url=$2
password=$(docker exec "$3-sign-in-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 120 -u "admin:$password" "$url/api/$path" "$@"
}
ask() {
  api "chat?client=web" -H "Content-Type: application/json" --data "{\"q\": \"/general $1\", \"create_new\": true, \"stream\": false}" |
    jq -e '.response == "Kept answer"' >/dev/null
}
docker exec -d "$3-khoj-1" python3 -c '
import http.server, json
class Model(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        allowed = self.headers["Authorization"] == "Bearer kept-secret"
        self.send_response(200 if allowed else 401)
        self.send_header("Content-Type", "text/event-stream" if body.get("stream") else "application/json")
        self.end_headers()
        said = {"role": "assistant", "content": "Kept answer"}
        answer = {"id": "kept", "created": 1, "model": "kept", "object": "chat.completion", "choices": [{"index": 0, "finish_reason": "stop", "message": said}]}
        if body.get("stream"):
            answer |= {"object": "chat.completion.chunk", "choices": [{"index": 0, "finish_reason": "stop", "delta": said}]}
        text = json.dumps(answer) if allowed else "{}"
        self.wfile.write((f"data: {text}\n\ndata: [DONE]\n\n" if body.get("stream") else text).encode())
http.server.ThreadingHTTPServer(("127.0.0.1", 9099), Model).serve_forever()'
case $1 in
seed)
  headers=$(mktemp)
  trap 'rm -f "$headers"' EXIT
  cookies=
  # Its cookies are for the domain only, so they go by hand.
  admin() {
    where=$1
    shift
    curl -fsS -m 60 -D "$headers" -u "admin:$password" -H "Host: app.example.com" -H "Referer: https://app.example.com/" -H "Cookie: $cookies" "$url/server/admin/$where" "$@"
    cookies="$cookies; $(tr -d '\r' <"$headers" | sed -n 's/^[Ss]et-[Cc]ookie: \([^;]*\).*/\1/p' | paste -sd ';')"
  }
  form() {
    path=$1
    shift
    page=$(mktemp)
    admin "$path" -o "$page"
    csrf=$(grep -o 'name="csrfmiddlewaretoken" value="[^"]*"' "$page" | head -n 1 | cut -d '"' -f 4)
    admin "$path" -o "$page" --data-urlencode "csrfmiddlewaretoken=$csrf" "$@"
    grep -q '^HTTP/1.1 302' "$headers" || { echo "the admin form was refused: $(grep -i error "$page")" >&2; exit 1; }
    rm "$page"
  }
  form login/ --data-urlencode "username=$(docker exec "$3-khoj-1" printenv KHOJ_ADMIN_EMAIL)" --data-urlencode "password=$password"
  form database/aimodelapi/1/change/ -d name=Kept -d api_key=kept-secret --data-urlencode api_base_url=http://127.0.0.1:9099/v1
  printf '# Kept note\nThe spare key of the boat is under the blue flowerpot.\n' | api content -X PUT -F "files=@-;filename=kept.md;type=text/markdown" >/dev/null
  printf '# Other note\nWater the tomatoes on Mondays.\n' | api content -X PATCH -F "files=@-;filename=other.md;type=text/markdown" >/dev/null
  ask "Kept question" || { echo "the model does not answer" >&2; exit 1; }
  ;;
verify)
  api "search?q=where%20do%20we%20hide%20what%20opens%20the%20ship&n=1" | jq -e '.[0].entry | contains("blue flowerpot")' >/dev/null || { echo "the note is gone" >&2; exit 1; }
  api "content/file?file_name=kept.md" | jq -e '.raw_text | contains("blue flowerpot")' >/dev/null || { echo "the note lost its text" >&2; exit 1; }
  id=$(api chat/sessions | jq -re '.[] | select(.slug | contains("Kept question")) | .conversation_id') || { echo "the conversation is gone" >&2; exit 1; }
  api "chat/history?conversation_id=$id" | jq -e '.response.chat | (.[0].message | contains("Kept question")) and .[1].message == "Kept answer"' >/dev/null || { echo "the conversation lost its text" >&2; exit 1; }
  ask "Again" || { echo "the model's key is gone" >&2; exit 1; }
  ;;
esac
