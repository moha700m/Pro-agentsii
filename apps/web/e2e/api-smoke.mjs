// End-to-end API check: sign up → save BYOK key (encrypted) → stream chat → persisted history.
// Usage: BASE=http://localhost:3000 node e2e/api-smoke.mjs   (mock provider must be running)
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";

const BASE = process.env.BASE ?? "http://localhost:3000";
const jar = new Map();
async function call(path, init = {}) {
  const headers = { origin: BASE, ...(init.headers ?? {}) };
  if (jar.size) headers.cookie = [...jar].map(([k, v]) => `${k}=${v}`).join("; ");
  const res = await fetch(BASE + path, { ...init, headers, redirect: "manual" });
  for (const c of res.headers.getSetCookie()) { const [kv] = c.split(";"); const i = kv.indexOf("="); jar.set(kv.slice(0, i), kv.slice(i + 1)); }
  return res;
}
const json = (b) => ({ method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(b) });

const email = `smoke+${Date.now()}@agentsii.test`;
let r = await call("/api/auth/sign-up/email", json({ email, password: "correct-horse-battery", name: "Smoke" }));
assert.equal(r.status, 200, `sign-up ${r.status} ${await r.text()}`);

r = await call("/api/chat", json({ id: randomUUID(), message: { id: "m1", role: "user", parts: [{ type: "text", text: "hi" }] }, provider: "custom", model: "mock-fast" }));
assert.equal(r.status, 400);
assert.equal((await r.json()).error, "no_key", "chat without key must ask for a key");

r = await call("/api/keys", json({ provider: "custom", apiKey: "sk-mock-agentsii-test", baseUrl: process.env.MOCK_URL ?? "http://127.0.0.1:4010/v1" }));
assert.equal(r.status, 201, `save key ${r.status} ${await r.clone().text()}`);
const saved = (await r.json()).key;
assert.equal(saved.last4, "test");
assert.ok(!JSON.stringify(saved).includes("sk-mock"), "API never echoes the key");

r = await call("/api/keys");
const listed = await r.text();
assert.ok(!listed.includes("sk-mock"), "key list never contains the secret");

r = await call("/api/models?provider=custom");
assert.deepEqual((await r.json()).models, ["mock-fast", "mock-smart"]);

const convoId = randomUUID();
r = await call("/api/chat", json({ id: convoId, message: { id: randomUUID(), role: "user", parts: [{ type: "text", text: "اختبار البث" }] }, provider: "custom", model: "mock-fast" }));
assert.equal(r.status, 200, `chat ${r.status}`);
assert.match(r.headers.get("content-type") ?? "", /text\/event-stream/);
let deltas = 0, text = "";
const reader = r.body.getReader(); const dec = new TextDecoder(); let buf = "";
for (;;) {
  const { value, done } = await reader.read(); if (done) break;
  buf += dec.decode(value, { stream: true });
  let i; while ((i = buf.indexOf("\n\n")) >= 0) {
    const line = buf.slice(0, i); buf = buf.slice(i + 2);
    if (!line.startsWith("data: ") || line === "data: [DONE]") continue;
    const ev = JSON.parse(line.slice(6));
    if (ev.type === "text-delta") { deltas++; text += ev.delta; }
  }
}
assert.ok(deltas > 5, `expected many SSE deltas, got ${deltas}`);
assert.ok(text.includes("اختبار البث"), "reply echoes the prompt");

await new Promise((res) => setTimeout(res, 500));
r = await call(`/api/conversations/${convoId}`);
const convo = await r.json();
assert.equal(convo.messages.length, 2, "user + assistant persisted");
assert.equal(convo.messages[1].role, "assistant");

// Another user cannot read it.
jar.clear();
await call("/api/auth/sign-up/email", json({ email: `other+${Date.now()}@agentsii.test`, password: "correct-horse-battery", name: "Other" }));
r = await call(`/api/conversations/${convoId}`);
assert.equal(r.status, 404, "conversations are private per user");

console.log(`✓ api smoke passed — ${deltas} streamed deltas, history persisted, keys never echoed, isolation enforced`);
