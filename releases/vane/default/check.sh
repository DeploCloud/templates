#!/bin/sh
# A model provider with its key and a chat about an uploaded file, through the app's own API. The model is a stand-in
# in the app's container, which signs in callers by that key. The file is searched again after the update.
set -eu
url=$2
password=$(docker exec "$3-sign-in-1" printenv ADMIN_PASSWORD)
api() {
  path=$1
  shift
  curl -fsS -m 90 -u "admin:$password" "$url/api/$path" "$@"
}
json() {
  path=$1
  shift
  api "$path" -H "Content-Type: application/json" "$@"
}
docker exec -d "$3-vane-1" node -e '
require("http").createServer((request, response) => {
  let text = "";
  request.on("data", (more) => (text += more)).on("end", () => {
    if (request.headers.authorization !== "Bearer kept-secret") return response.writeHead(401).end();
    const body = JSON.parse(text);
    const json = (value) => response.writeHead(200, { "Content-Type": "application/json" }).end(JSON.stringify(value));
    if (request.url.endsWith("/embeddings")) {
      const vector = Buffer.from(new Float32Array([1, 2, 3, 4]).buffer).toString("base64");
      return json({ object: "list", model: "kept", data: [body.input].flat().map((_, index) => ({ object: "embedding", index, embedding: vector })) });
    }
    const flags = ["skipSearch", "academicSearch", "discussionSearch", "showWeatherWidget", "showStockWidget", "showCalculationWidget"];
    if (!body.stream) {
      const content = JSON.stringify({ classification: { personalSearch: true, ...Object.fromEntries(flags.map((flag) => [flag, false])) }, standaloneFollowUp: "Kept question" });
      return json({ id: "kept", object: "chat.completion", choices: [{ index: 0, finish_reason: "stop", message: { role: "assistant", content } }] });
    }
    const search = body.tools && !body.messages.some(({ role }) => role === "tool");
    const call = { index: 0, id: "kept", type: "function", function: { name: "uploads_search", arguments: JSON.stringify({ queries: ["kept"] }) } };
    const delta = search ? { tool_calls: [call] } : { content: body.tools ? "" : "Kept answer" };
    response.writeHead(200, { "Content-Type": "text/event-stream" });
    response.write(`data: ${JSON.stringify({ id: "kept", object: "chat.completion.chunk", choices: [{ index: 0, delta, finish_reason: "stop" }] })}\n\n`);
    response.end("data: [DONE]\n\n");
  });
}).listen(9099, "127.0.0.1");'
sleep 2
ask() {
  json chat --data "{\"message\": {\"messageId\": \"$1\", \"chatId\": \"$1\", \"content\": \"Kept question\"}, \"optimizationMode\": \"speed\", \"files\": [\"$file\"],
    \"chatModel\": {\"providerId\": \"$provider\", \"key\": \"kept\"}, \"embeddingModel\": {\"providerId\": \"$provider\", \"key\": \"kept\"}}"
}
case $1 in
seed)
  provider=$(json providers --data '{"type": "openai", "name": "Kept provider", "config": {"apiKey": "kept-secret", "baseURL": "http://127.0.0.1:9099/v1"}}' | jq -re .provider.id)
  for type in chat embedding; do json "providers/$provider/models" --data "{\"type\": \"$type\", \"key\": \"kept\", \"name\": \"Kept model\"}" >/dev/null; done
  file=$(printf 'Kept file' | api uploads -F "files=@-;filename=kept.txt;type=text/plain" -F "embedding_model_provider_id=$provider" -F embedding_model_key=kept | jq -re '.files[0].fileId')
  ask kept >/dev/null
  for _ in $(seq 15); do
    api chats/kept | jq -e '.messages[0].status == "completed"' >/dev/null && exit
    sleep 1
  done
  echo "the answer was not saved: $(api chats/kept)" >&2
  exit 1
  ;;
verify)
  chat=$(api chats/kept) || { echo "the chat is gone" >&2; exit 1; }
  echo "$chat" | jq -e '.chat.title == "Kept question" and any(.messages[0].responseBlocks[]; .data == "Kept answer")' >/dev/null || { echo "the chat lost its text" >&2; exit 1; }
  file=$(echo "$chat" | jq -re '.chat.files[] | select(.name == "kept.txt") | .fileId') || { echo "the chat lost its file" >&2; exit 1; }
  provider=$(api providers | jq -re '.providers[] | select(.name == "Kept provider") | .id') || { echo "the provider is gone" >&2; exit 1; }
  answer=$(ask "$(openssl rand -hex 20)")
  echo "$answer" | jq -e 'select(.block.type == "source") | any(.block.data[]; .content == "Kept file")' >/dev/null || { echo "the file is gone, or the key: $answer" >&2; exit 1; }
  ;;
esac
