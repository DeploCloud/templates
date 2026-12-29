#!/bin/sh
# A knowledge base with a document it has read and an embedding model with its key, through the app's own API. The model
# is a stand-in in the app's container, which signs in callers by that key.
set -eu
url=$2
api() {
  path=$1
  shift
  curl -fsS -m 60 -H "Authorization: Bearer ${token:-}" "$url/api/v1/$path" "$@"
}
json="Content-Type: application/json"
login=$(jq -n --arg email "$(docker exec "$3-weknora-app-1" printenv ADMIN_EMAIL)" --arg password "$(docker exec "$3-weknora-app-1" printenv ADMIN_PASSWORD)" '{$email, $password}')
for _ in $(seq 10); do
  token=$(api auth/login -H "$json" --data "$login" 2>/dev/null | jq -re .token) && break
  sleep 2
done
[ -n "${token:-}" ] || { echo "cannot log in" >&2; exit 1; }
docker exec -d "$3-weknora-app-1" python3 -c '
import http.server, json
class Model(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        known = self.headers["Authorization"] == "Bearer kept-secret"
        texts = [body["input"]] if isinstance(body["input"], str) else body["input"]
        data = [{"object": "embedding", "index": i, "embedding": [1.0, 2.0, 3.0, 4.0]} for i in range(len(texts))]
        answer = json.dumps({"object": "list", "model": "kept", "data": data}).encode()
        self.send_response(200 if known else 401)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(answer if known else b"{}")
http.server.ThreadingHTTPServer(("127.0.0.1", 9099), Model).serve_forever()'
sleep 2
# By its vectors alone: WeKnora 0.9.1 cannot search by words with the PostgreSQL it asks for.
found() {
  api "knowledge-bases/$1/hybrid-search" -H "$json" --data '{"query_text": "lighthouse", "match_count": 5, "disable_keywords_match": true}' |
    jq -e 'any(.data[]; .content | contains("lighthouse"))' >/dev/null || { echo "the search does not find the document, or the key of the model is gone" >&2; exit 1; }
}
case $1 in
seed)
  api system/admin/settings/ssrf.whitelist -X PUT -H "$json" --data '{"value": ["127.0.0.1"]}' >/dev/null
  model=$(api models -H "$json" --data '{"name": "kept", "type": "Embedding", "source": "remote", "parameters": {
    "provider": "generic", "base_url": "http://127.0.0.1:9099/v1", "api_key": "kept-secret", "embedding_parameters": {"dimension": 4}}}' | jq -re .data.id)
  base=$(api knowledge-bases -H "$json" --data "{\"name\": \"Kept base\", \"description\": \"Kept text\", \"embedding_model_id\": \"$model\"}" | jq -re .data.id)
  document=$(printf 'Kept file: the keeper of the lighthouse writes every night.' | api "knowledge-bases/$base/knowledge/file" -F "file=@-;filename=kept.md;type=text/markdown" | jq -re .data.id)
  for _ in $(seq 60); do
    state=$(api "knowledge/$document" | jq -r '.data.parse_status + " " + .data.error_message')
    case $state in completed*) break ;; failed*) break ;; esac
    sleep 2
  done
  case $state in completed*) ;; *) echo "the document is not read: $state" >&2; exit 1 ;; esac
  found "$base"
  ;;
verify)
  base=$(api knowledge-bases | jq -re '.data[] | select(.name == "Kept base" and .description == "Kept text") | .id') || { echo "the knowledge base is gone" >&2; exit 1; }
  document=$(api "knowledge-bases/$base/knowledge" | jq -re '.data[] | select(.file_name == "kept.md" and .parse_status == "completed") | .id') || { echo "the document is gone" >&2; exit 1; }
  api "knowledge/$document/download" | grep -q "keeper of the lighthouse" || { echo "its file is gone" >&2; exit 1; }
  found "$base"
  ;;
esac
