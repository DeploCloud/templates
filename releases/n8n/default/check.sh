#!/bin/sh
# An owner, a credential and a published workflow that only answers a request carrying the credential's secret.
set -eu
docker exec -i "$3-n8n-1" node - "$1" <<'JS'
const base = "http://127.0.0.1:5678";
const owner = { email: "keeper@example.com", password: "Kept-by-Deplo-2026" };
const secret = "kept-secret";
const expect = (value, why) => {
  if (value) return value;
  console.error(why);
  process.exit(1);
};
setTimeout(() => expect(false, "timed out"), 120_000);

let cookie = "";
async function rest(method, path, body) {
  const answer = await fetch(`${base}/rest/${path}`, {
    method,
    headers: { "Content-Type": "application/json", "browser-id": "kept", cookie },
    body: body && JSON.stringify(body),
  });
  const text = await answer.text();
  expect(answer.ok, `${method} /rest/${path} answered ${answer.status}: ${text.slice(0, 500)}`);
  cookie ||= answer.headers.getSetCookie().map((value) => value.split(";")[0]).join("; ");
  return JSON.parse(text).data;
}
const hook = (key) => fetch(`${base}/webhook/kept`, { headers: { "x-kept": key } });

// It answers "n8n is starting up" with a 200 while its migrations run.
async function ready() {
  while (!(await fetch(`${base}/healthz/readiness`).catch(() => null))?.ok) await new Promise((done) => setTimeout(done, 500));
}

async function seed() {
  await rest("POST", "owner/setup", { ...owner, firstName: "Kept", lastName: "Owner" });
  const credential = await rest("POST", "credentials", {
    name: "Kept credential", type: "httpHeaderAuth", data: { name: "x-kept", value: secret },
  });
  const workflow = await rest("POST", "workflows", {
    name: "Kept workflow",
    nodes: [{
      id: "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a01", name: "Webhook", type: "n8n-nodes-base.webhook", typeVersion: 2, position: [0, 0],
      webhookId: "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a02",
      parameters: { path: "kept", authentication: "headerAuth", responseMode: "lastNode" },
      credentials: { httpHeaderAuth: { id: credential.id, name: credential.name } },
    }, {
      id: "2f3c6c1e-7f0b-4f0e-9f57-6f1f5a4f0a03", name: "Code", type: "n8n-nodes-base.code", typeVersion: 2, position: [220, 0],
      parameters: { jsCode: "return [{ json: { kept: 6 * 7 } }];" },
    }],
    connections: { Webhook: { main: [[{ node: "Code", type: "main", index: 0 }]] } },
    settings: { executionOrder: "v1" },
  });
  await rest("POST", `workflows/${workflow.id}/activate`, { versionId: workflow.versionId });
}

async function verify() {
  await rest("POST", "login", { emailOrLdapLoginId: owner.email, password: owner.password });
  const workflows = await rest("GET", "workflows");
  expect(workflows.some(({ name }) => name === "Kept workflow"), "the workflow is gone");
  expect((await hook("wrong")).status === 403, "the workflow is not published, or its credential is gone");
  const answer = await hook(secret);
  const text = await answer.text();
  expect(answer.ok && text.includes('"kept":42'), `the workflow answered ${answer.status}: ${text}`);
}

ready().then(process.argv[2] === "seed" ? seed : verify).then(() => process.exit(0), (error) => expect(false, error.stack));
JS
