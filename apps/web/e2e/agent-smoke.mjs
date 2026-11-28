// Phase 2 API e2e: tools, approval gate (approve + deny), resumable stream after a drop,
// auto-team, remote MCP, skills/agents, API tokens. Needs the app + e2e/mock-provider.mjs.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";

const BASE = process.env.BASE ?? "http://localhost:3000";
const MOCK = process.env.MOCK_URL ?? "http://127.0.0.1:4010/v1";
const jar = new Map();
let bearer = null;
async function call(path, init = {}) {
  const headers = { origin: BASE, ...(init.headers ?? {}) };
  if (bearer) headers.authorization = `Bearer ${bearer}`;
  else if (jar.size) headers.cookie = [...jar].map(([k, v]) => `${k}=${v}`).join("; ");
  const res = await fetch(BASE + path, { ...init, headers, redirect: "manual" });
  for (const c of res.headers.getSetCookie()) { const [kv] = c.split(";"); const i = kv.indexOf("="); jar.set(kv.slice(0, i), kv.slice(i + 1)); }
  return res;
}
const json = (b, method = "POST") => ({ method, headers: { "content-type": "application/json" }, body: JSON.stringify(b) });

/** Reads an SSE UI stream; `onEvent` may return "stop" to drop the connection early. */
async function readStream(res, onEvent = () => {}) {
  const events = [];
  const reader = res.body.getReader(); const dec = new TextDecoder(); let buf = "";
  outer: for (;;) {
    const { value, done } = await reader.read(); if (done) break;
    buf += dec.decode(value, { stream: true });
    let i; while ((i = buf.indexOf("\n\n")) >= 0) {
      const line = buf.slice(0, i); buf = buf.slice(i + 2);
      if (!line.startsWith("data: ") || line === "data: [DONE]") continue;
      const ev = JSON.parse(line.slice(6));
      events.push(ev);
      if ((await onEvent(ev)) === "stop") { await reader.cancel(); break outer; }
    }
  }
  return events;
}
const textOf = (evs) => evs.filter((e) => e.type === "text-delta").map((e) => e.delta).join("");
const send = (convo, text, extra = {}) => call("/api/chat", json({ id: convo, message: { id: randomUUID(), role: "user", parts: [{ type: "text", text }] }, provider: "custom", model: "mock-fast", ...extra }));
const approve = (workflowRunId, toolCallId, approved) => call("/api/approvals", json({ workflowRunId, toolCallId, approved }));

// ── setup
const email = `agent+${Date.now()}@agentsii.test`;
let r = await call("/api/auth/sign-up/email", json({ email, password: "correct-horse-battery", name: "Agent" }));
assert.equal(r.status, 200, `sign-up ${r.status}`);
r = await call("/api/keys", json({ provider: "custom", apiKey: "sk-mock-agentsii-test", baseUrl: MOCK }));
assert.equal(r.status, 201);

// ── 1. tool call (no approval needed)
let convo = randomUUID();
r = await send(convo, "calc twelve times seven");
assert.equal(r.status, 200);
assert.ok(r.headers.get("x-workflow-run-id"), "workflow run id header");
let evs = await readStream(r);
const out = evs.find((e) => e.type === "tool-output-available");
assert.ok(evs.some((e) => e.type === "tool-input-available" && e.toolName === "calculator"), "calculator called");
assert.equal(out?.output?.result, 84, "calculator result 84");
assert.match(textOf(evs), /84/, "model reports the tool result");
assert.equal(evs.at(-1).type, "finish");
await new Promise((res) => setTimeout(res, 300));
let c = await (await call(`/api/conversations/${convo}`)).json();
const saved = c.messages.at(-1);
assert.equal(saved.role, "assistant");
assert.ok(saved.parts.some((p) => p.type === "tool-calculator" && p.state === "output-available"), "tool part persisted");
assert.ok(saved.metadata?.usage?.inputTokens > 0, "usage recorded");
console.log("✓ tool call + persistence");

// ── 2. approval gate: approve
convo = randomUUID();
r = await send(convo, "fetch the test page");
let wfRun = r.headers.get("x-workflow-run-id");
evs = await readStream(r, async (ev) => {
  if (ev.type === "data-approval" && ev.data.status === "pending") {
    const a = await approve(wfRun, ev.data.toolCallId, true);
    assert.equal(a.status, 200, `approve ${a.status}`);
  }
});
assert.ok(evs.some((e) => e.type === "data-approval" && e.data.status === "approved"));
assert.match(JSON.stringify(evs.find((e) => e.type === "tool-output-available")?.output ?? {}), /falcon/, "web_fetch ran after approval");
console.log("✓ approval → approved → tool ran");

// ── 3. approval gate: deny + double-decision rejected
convo = randomUUID();
r = await send(convo, "fetch it again");
wfRun = r.headers.get("x-workflow-run-id");
let decided;
evs = await readStream(r, async (ev) => {
  if (ev.type === "data-approval" && ev.data.status === "pending") {
    decided = ev.data.toolCallId;
    assert.equal((await approve(wfRun, decided, false)).status, 200);
  }
});
assert.ok(evs.some((e) => e.type === "data-approval" && e.data.status === "denied"));
assert.match(JSON.stringify(evs.find((e) => e.type === "tool-output-available")?.output ?? {}), /denied/);
assert.equal((await approve(wfRun, decided, true)).status, 409, "cannot re-decide");
console.log("✓ approval → denied (and cannot be re-decided)");

// ── 4. resumable stream: drop the connection while paused, approve, then resume
convo = randomUUID();
r = await send(convo, "fetch with a dropped connection");
wfRun = r.headers.get("x-workflow-run-id");
let pending, count = 0;
await readStream(r, (ev) => { count++; if (ev.type === "data-approval" && ev.data.status === "pending") { pending = ev.data.toolCallId; return "stop"; } });
assert.ok(pending, "saw the approval request before dropping");
assert.equal((await approve(wfRun, pending, true)).status, 200);
r = await call(`/api/chat/${wfRun}/stream?startIndex=${count}`);
assert.equal(r.status, 200);
evs = await readStream(r);
assert.ok(!evs.some((e) => e.type === "start"), "resume skips chunks already received");
assert.match(textOf(evs), /falcon/, "resumed stream carries the rest of the answer");
assert.equal(evs.at(-1).type, "finish");
r = await call(`/api/chat/${convo}/stream?startIndex=0`);
assert.equal(r.status, 204, "no active run after finish");
console.log("✓ resumable stream after a dropped connection");

// ── 5. auto-team
convo = randomUUID();
r = await send(convo, "خطط ونفذ: احسب 12*7 واكتب فقرة", { mode: "team" });
evs = await readStream(r);
const teams = evs.filter((e) => e.type === "data-team").map((e) => e.data);
const final = teams.at(-1);
assert.equal(final.status, "done");
assert.equal(final.agents.length, 2);
assert.deepEqual(Object.values(final.results).map((x) => x.status), ["done", "done", "done"]);
assert.match(final.results.s1.output, /84/, "member used the calculator");
assert.match(textOf(evs), /الخلاصة/, "orchestrator streamed the merged answer");
console.log("✓ auto-team: plan → 3 steps in 2 waves → merged answer");

// ── 6. skills + agents
r = await call("/api/skills", json({ name: "Saudi tone", summary: "write in Saudi dialect", instructions: "Always answer in Saudi Arabic dialect." }));
assert.equal(r.status, 201);
const skillId = (await r.json()).skill.id;
r = await call("/api/agents", json({ name: "Calc bot", instructions: "You compute.", tools: ["calculator", "nope"], skills: [skillId, randomUUID()], approval: "auto" }));
assert.equal(r.status, 201);
const ag = (await r.json()).agent;
assert.deepEqual(ag.tools, [{ id: "calculator" }]);
assert.deepEqual(ag.skills, [skillId]);
r = await send(randomUUID(), "calc please", { agentId: ag.id });
evs = await readStream(r);
assert.equal(evs.find((e) => e.type === "tool-output-available")?.output?.result, 84);
console.log("✓ skills + agents (saved agent runs with its tools)");

// ── 7. remote MCP (none auth) + approval
r = await call("/api/mcp", json({ name: "mock", url: MOCK.replace(/\/v1$/, "/mcp") }));
const mcpRes = await r.json();
assert.equal(mcpRes.status, "connected", JSON.stringify(mcpRes));
assert.deepEqual(mcpRes.tools, ["echo"]);
convo = randomUUID();
r = await send(convo, "use mcp please");
wfRun = r.headers.get("x-workflow-run-id");
evs = await readStream(r, async (ev) => { if (ev.type === "data-approval" && ev.data.status === "pending") await approve(wfRun, ev.data.toolCallId, true); });
assert.match(JSON.stringify(evs.find((e) => e.type === "tool-output-available")?.output ?? {}), /echo: hello from agentsii/);
r = await call("/api/mcp", json({ name: "evil", url: "http://169.254.169.254/latest" }));
assert.equal(r.status, 400, "SSRF guard blocks metadata IP");
console.log("✓ remote MCP tool via approval; SSRF blocked");

// ── 8. API tokens (iOS)
r = await call("/api/tokens", json({ name: "iPhone", days: 30 }));
assert.equal(r.status, 201);
const tok = (await r.json()).token;
assert.match(tok.token, /^agsk_/);
r = await call("/api/tokens");
assert.ok(!(await r.text()).includes(tok.token), "token never listed");
bearer = tok.token;
r = await call("/api/me");
assert.equal((await r.json()).user.email, email, "bearer token authenticates");
r = await call("/api/tokens");
assert.equal(r.status, 401, "tokens cannot manage tokens");
r = await send(randomUUID(), "hello from iOS");
assert.equal(r.status, 200);
assert.match(textOf(await readStream(r)), /hello from iOS/);
bearer = null;
r = await call(`/api/tokens/${tok.id}`, { method: "DELETE" });
assert.equal(r.status, 200);
bearer = tok.token;
assert.equal((await call("/api/me")).status, 401, "revoked token rejected");
bearer = "agsk_forged";
assert.equal((await call("/api/me")).status, 401);
bearer = null;
console.log("✓ API tokens: create, use from iOS, revoke");

// ── 9. isolation: another user can't approve or resume my runs
const jar1 = new Map(jar); jar.clear();
r = await call("/api/auth/sign-up/email", json({ email: `other+${Date.now()}@agentsii.test`, password: "correct-horse-battery", name: "Other" }));
assert.equal(r.status, 200);
assert.equal((await approve(wfRun, "x", true)).status, 404);
assert.equal((await call(`/api/chat/${wfRun}/stream?startIndex=0`)).status, 204);
jar.clear(); for (const [k, v] of jar1) jar.set(k, v);
console.log("✓ isolation");
console.log("✓ agent smoke passed");
